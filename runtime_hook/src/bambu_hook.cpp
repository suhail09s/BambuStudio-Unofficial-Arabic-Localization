#include "bambu_hook.hpp"
#include "arabic_shaper.hpp"
#include "../third_party/minhook/MinHook.h"

#include <algorithm>
#include <cctype>
#include <cfloat>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace bambu_ar {

namespace {

struct AddonConfig {
    bool enabled = true;
    bool logging = false;
    bool bidi_shaping = true;
    float font_scale = 1.10f;
    std::string font_regular; // filename in resources/fonts or Windows/Fonts, or full path
    std::string font_bold;
};

AddonConfig g_cfg;
FILE* g_log_file = nullptr;

std::string trim_ascii(const std::string& s) {
    size_t a = 0;
    while (a < s.size() && std::isspace(static_cast<unsigned char>(s[a]))) ++a;
    size_t b = s.size();
    while (b > a && std::isspace(static_cast<unsigned char>(s[b - 1]))) --b;
    return s.substr(a, b - a);
}

std::wstring utf8_to_wide(const std::string& s) {
    if (s.empty()) return {};
    int needed = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (needed <= 0) return {};
    std::wstring w(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], needed);
    return w;
}

std::string wide_to_utf8(const std::wstring& w) {
    if (w.empty()) return {};
    int needed = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (needed <= 0) return {};
    std::string s(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), &s[0], needed, nullptr, nullptr);
    return s;
}

std::wstring get_appdata_w() {
    DWORD len = GetEnvironmentVariableW(L"APPDATA", nullptr, 0);
    if (len == 0) return {};
    std::wstring buf(len, L'\0');
    DWORD got = GetEnvironmentVariableW(L"APPDATA", &buf[0], len);
    if (got == 0) return {};
    buf.resize(got);
    return buf;
}

void parse_config_file(const std::wstring& path, AddonConfig& cfg) {
    FILE* f = nullptr;
    if (_wfopen_s(&f, path.c_str(), L"r") != 0 || !f) return;
    char line_buf[1024];
    while (std::fgets(line_buf, sizeof(line_buf), f)) {
        std::string line = trim_ascii(line_buf);
        if (line.empty() || line[0] == '#' || line[0] == ';' || line[0] == '[') continue;
        // Strip UTF-8 BOM if present on first line
        if (line.size() >= 3 && static_cast<unsigned char>(line[0]) == 0xEF &&
            static_cast<unsigned char>(line[1]) == 0xBB && static_cast<unsigned char>(line[2]) == 0xBF) {
            line.erase(0, 3);
        }
        size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string k = trim_ascii(line.substr(0, eq));
        std::string v = trim_ascii(line.substr(eq + 1));
        if (k == "enabled") cfg.enabled = (v != "0" && v != "false");
        else if (k == "logging") cfg.logging = (v == "1" || v == "true");
        else if (k == "bidi_shaping") cfg.bidi_shaping = (v != "0" && v != "false");
        else if (k == "font_scale") {
            float sc = static_cast<float>(std::atof(v.c_str()));
            if (sc >= 0.65f && sc <= 1.80f) cfg.font_scale = sc;
        }
        else if (k == "font_regular") cfg.font_regular = v;
        else if (k == "font_bold") cfg.font_bold = v;
    }
    std::fclose(f);
}

void load_addon_config(const std::wstring& exe_dir_w) {
    if (!exe_dir_w.empty()) {
        parse_config_file(exe_dir_w + L"\\bambu_arabic.ini", g_cfg);
    }
    std::wstring appdata = get_appdata_w();
    if (!appdata.empty()) {
        parse_config_file(appdata + L"\\BambuStudio\\arabic_addon.ini", g_cfg);
    }
}

void log_msg(const char* fmt, ...) {
    if (!g_cfg.logging) return;
    if (!g_log_file) {
        std::wstring appdata = get_appdata_w();
        if (!appdata.empty()) {
            std::wstring path = appdata + L"\\BambuStudio\\arabic_hook.log";
            _wfopen_s(&g_log_file, path.c_str(), L"w");
        }
    }
    if (!g_log_file) return;
    va_list args;
    va_start(args, fmt);
    vfprintf(g_log_file, fmt, args);
    va_end(args);
    fprintf(g_log_file, "\n");
    fflush(g_log_file);
}

struct SectionInfo {
    uint32_t va;
    uint32_t vsize;
};

struct ModuleLayout {
    const uint8_t* base = nullptr;
    uint32_t image_size = 0;
    SectionInfo text{};
    SectionInfo data{};
    std::vector<SectionInfo> ro_sections;
    const IMAGE_RUNTIME_FUNCTION_ENTRY* pdata = nullptr;
    size_t pdata_count = 0;
};

bool parse_module(HMODULE mod, ModuleLayout& out) {
    out.base = reinterpret_cast<const uint8_t*>(mod);
    auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(out.base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
    auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(out.base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return false;
    out.image_size = nt->OptionalHeader.SizeOfImage;

    auto* sec = IMAGE_FIRST_SECTION(nt);
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        char name[9] = {};
        std::memcpy(name, sec[i].Name, 8);
        SectionInfo si{sec[i].VirtualAddress, sec[i].Misc.VirtualSize};
        if (std::strcmp(name, ".text") == 0) {
            out.text = si;
        } else if (std::strcmp(name, ".data") == 0) {
            out.data = si;
        } else if ((sec[i].Characteristics & IMAGE_SCN_MEM_READ) &&
                   !(sec[i].Characteristics & IMAGE_SCN_MEM_WRITE)) {
            out.ro_sections.push_back(si);
        }
    }

    const auto& exc = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
    if (exc.VirtualAddress && exc.Size) {
        out.pdata = reinterpret_cast<const IMAGE_RUNTIME_FUNCTION_ENTRY*>(out.base + exc.VirtualAddress);
        out.pdata_count = exc.Size / sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY);
    }
    return out.text.va != 0 && out.pdata != nullptr;
}

uint32_t find_string_rva(const ModuleLayout& m, const char* needle) {
    size_t len = std::strlen(needle) + 1; // include NUL
    for (const auto& s : m.ro_sections) {
        if (s.vsize < len) continue;
        const uint8_t* p = m.base + s.va;
        const uint8_t* end = p + s.vsize - len;
        for (const uint8_t* cur = p; cur <= end; ++cur) {
            if (cur[0] == static_cast<uint8_t>(needle[0]) &&
                (cur == p || cur[-1] == 0) &&
                std::memcmp(cur, needle, len) == 0) {
                return static_cast<uint32_t>(cur - m.base);
            }
        }
    }
    return 0;
}

std::vector<uint32_t> find_lea_xrefs(const ModuleLayout& m, uint32_t target_rva) {
    std::vector<uint32_t> hits;
    if (!target_rva) return hits;
    const uint8_t* p = m.base + m.text.va;
    uint32_t n = m.text.vsize;
    for (uint32_t i = 0; i + 7 <= n; ++i) {
        uint8_t b0 = p[i];
        uint8_t b1 = p[i + 1];
        if ((b0 == 0x48 || b0 == 0x4C) && b1 == 0x8D) {
            uint8_t modrm = p[i + 2];
            if ((modrm & 0xC7) == 0x05) {
                int32_t disp = 0;
                std::memcpy(&disp, p + i + 3, 4);
                uint32_t insn_rva = m.text.va + i;
                if (insn_rva + 7 + disp == target_rva) {
                    hits.push_back(insn_rva);
                }
            }
        }
    }
    return hits;
}

const IMAGE_RUNTIME_FUNCTION_ENTRY* lookup_rf(const ModuleLayout& m, uint32_t rva) {
    size_t lo = 0, hi = m.pdata_count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        const auto& e = m.pdata[mid];
        if (rva < e.BeginAddress) hi = mid;
        else if (rva >= e.EndAddress) lo = mid + 1;
        else return &e;
    }
    return nullptr;
}

// Walks UNW_FLAG_CHAININFO unwind entries to recover the true function entry RVA.
const IMAGE_RUNTIME_FUNCTION_ENTRY* get_top_function(const ModuleLayout& m, uint32_t rva) {
    const IMAGE_RUNTIME_FUNCTION_ENTRY* rf = lookup_rf(m, rva);
    int guard = 0;
    while (rf && guard++ < 16) {
        const uint8_t* uw = m.base + rf->UnwindInfoAddress;
        uint8_t flags = uw[0] >> 3;
        if (!(flags & 0x04)) {
            return rf;
        }
        uint8_t count_of_codes = uw[2];
        size_t chain_off = 4 + ((static_cast<size_t>(count_of_codes) + 1) & ~size_t(1)) * 2;
        rf = reinterpret_cast<const IMAGE_RUNTIME_FUNCTION_ENTRY*>(uw + chain_off);
    }
    return rf;
}

std::vector<uint32_t> find_call_xrefs(const ModuleLayout& m, uint32_t target_rva) {
    std::vector<uint32_t> hits;
    const uint8_t* p = m.base + m.text.va;
    uint32_t n = m.text.vsize;
    for (uint32_t i = 0; i + 5 <= n; ++i) {
        if (p[i] == 0xE8) {
            int32_t disp = 0;
            std::memcpy(&disp, p + i + 1, 4);
            uint32_t insn_rva = m.text.va + i;
            if (insn_rva + 5 + disp == target_rva) {
                hits.push_back(insn_rva);
            }
        }
    }
    return hits;
}

// Exact layout matching upstream_BambuStudio/src/imgui/imgui.h (ImWchar = unsigned short)
struct ImFontConfigLayout {
    void* FontData;
    int FontDataSize;
    bool FontDataOwnedByAtlas;
    int FontNo;
    float SizePixels;
    int OversampleH;
    int OversampleV;
    bool PixelSnapH;
    float GlyphExtraSpacing[2];
    float GlyphOffset[2];
    const uint16_t* GlyphRanges;
    float GlyphMinAdvanceX;
    float GlyphMaxAdvanceX;
    bool MergeMode;
    unsigned int FontBuilderFlags;
    float RasterizerMultiply;
    uint16_t EllipsisChar;
    char Name[40];
    void* DstFont;
};
static_assert(offsetof(ImFontConfigLayout, MergeMode) == 0x48, "ImFontConfig MergeMode offset mismatch");
static_assert(sizeof(ImFontConfigLayout) == 0x88, "ImFontConfig sizeof mismatch");

struct ImVec2Hook {
    float x;
    float y;
    ImVec2Hook() : x(0.0f), y(0.0f) {}
};

// Originals
using AddFontFromFileTTF_t = void*(__fastcall*)(void* atlas, const char* filename, float size_pixels, const ImFontConfigLayout* cfg, const uint16_t* ranges);
using CalcTextSizeA_t = ImVec2Hook*(__fastcall*)(void* font, ImVec2Hook* out_ret, float size, float max_width, float wrap_width, const char* text_begin, const char* text_end, const char** remaining);
using RenderText_t = void(__fastcall*)(void* font, void* draw_list, float size, uint64_t pos_packed, uint32_t col, const void* clip_rect, const char* text_begin, const char* text_end, float wrap_width, bool cpu_fine_clip);
using GetLanguageInfo_t = void*(__fastcall*)(int lang);
using WxStringAssign_t = void*(__fastcall*)(void* wxstr, const char* cstr);

AddFontFromFileTTF_t g_orig_AddFontFromFileTTF = nullptr;
CalcTextSizeA_t g_orig_CalcTextSizeA = nullptr;
RenderText_t g_orig_RenderText = nullptr;
GetLanguageInfo_t g_GetLanguageInfo = nullptr;
WxStringAssign_t g_WxStringAssign = nullptr;

// current_language_code_safe hook
using CurrentLangSafe_t = void*(__fastcall*)(void* this_app, void* out_wxstr);
CurrentLangSafe_t g_orig_CurrentLangSafe = nullptr;

bool g_arabic_active = false;
std::string g_exe_dir;

bool file_exists(const std::string& p) {
    std::wstring wp = utf8_to_wide(p);
    if (wp.empty()) return false;
    DWORD attr = GetFileAttributesW(wp.c_str());
    return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

std::string get_windows_fonts_utf8() {
    wchar_t win_dir[MAX_PATH] = {};
    UINT n = GetWindowsDirectoryW(win_dir, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return {};
    return wide_to_utf8(std::wstring(win_dir) + L"\\Fonts\\");
}

std::string resolve_custom_font(const std::string& spec, const std::string& dir) {
    if (spec.empty()) return {};
    if (file_exists(spec)) return spec;
    if (!dir.empty() && file_exists(dir + spec)) return dir + spec;
    if (!g_exe_dir.empty() && file_exists(g_exe_dir + "\\resources\\fonts\\" + spec)) {
        return g_exe_dir + "\\resources\\fonts\\" + spec;
    }
    std::string wf_dir = get_windows_fonts_utf8();
    if (!wf_dir.empty() && file_exists(wf_dir + spec)) {
        return wf_dir + spec;
    }
    return {};
}

std::string find_arabic_font_for(const char* orig_filename) {
    bool is_bold = (orig_filename && (std::strstr(orig_filename, "Bold") || std::strstr(orig_filename, "bold")));
    std::string dir;
    if (orig_filename) {
        const char* slash = std::strrchr(orig_filename, '/');
        const char* bslash = std::strrchr(orig_filename, '\\');
        const char* last = slash > bslash ? slash : bslash;
        if (last) dir.assign(orig_filename, static_cast<size_t>(last - orig_filename + 1));
    }

    std::string custom = resolve_custom_font(is_bold ? g_cfg.font_bold : g_cfg.font_regular, dir);
    if (!custom.empty()) return custom;
    if (is_bold && !g_cfg.font_regular.empty()) {
        std::string custom_reg = resolve_custom_font(g_cfg.font_regular, dir);
        if (!custom_reg.empty()) return custom_reg;
    }

    std::string wf_dir = get_windows_fonts_utf8();
    if (!wf_dir.empty()) {
        std::string segoe = wf_dir + (is_bold ? "segoeuib.ttf" : "segoeui.ttf");
        if (file_exists(segoe)) return segoe;
    }

    if (!dir.empty()) {
        std::string cand = dir + (is_bold ? "NotoSansArabic-Bold.ttf" : "NotoSansArabic-Regular.ttf");
        if (file_exists(cand)) return cand;
        std::string reg = dir + "NotoSansArabic-Regular.ttf";
        if (file_exists(reg)) return reg;
    }
    if (!g_exe_dir.empty()) {
        std::string cand = g_exe_dir + "\\resources\\fonts\\" + (is_bold ? "NotoSansArabic-Bold.ttf" : "NotoSansArabic-Regular.ttf");
        if (file_exists(cand)) return cand;
    }
    if (!wf_dir.empty()) {
        std::string tahoma = wf_dir + (is_bold ? "tahomabd.ttf" : "tahoma.ttf");
        if (file_exists(tahoma)) return tahoma;
    }
    return {};
}

void* __fastcall Hook_AddFontFromFileTTF(void* atlas, const char* filename, float size_pixels, const ImFontConfigLayout* cfg, const uint16_t* ranges) {
    void* font = g_orig_AddFontFromFileTTF(atlas, filename, size_pixels, cfg, ranges);
    if (!font || !filename) return font;

    thread_local bool in_arabic_merge = false;
    if (in_arabic_merge) return font;
    if (cfg && cfg->MergeMode) return font;

    // Merge Arabic glyphs onto any primary UI font (supports older/newer Bambu Studio font names)
    bool is_primary = std::strstr(filename, "HarmonyOS_Sans") != nullptr ||
                      std::strstr(filename, "NanumGothic") != nullptr ||
                      std::strstr(filename, "SourceHanSans") != nullptr ||
                      std::strstr(filename, "NotoSans-Regular") != nullptr ||
                      std::strstr(filename, "NotoSans-Bold") != nullptr ||
                      std::strstr(filename, "Roboto-") != nullptr;
    if (!is_primary) return font;

    std::string ar_font = find_arabic_font_for(filename);
    if (ar_font.empty()) {
        log_msg("AddFontFromFileTTF: no Arabic font found for %s", filename);
        return font;
    }

    static const uint16_t kArabicRanges[] = {
        0x0600, 0x06FF,
        0x0750, 0x077F,
        0x08A0, 0x08FF,
        0x200C, 0x200F,
        0xFB50, 0xFDFF,
        0xFE70, 0xFEFF,
        0
    };

    ImFontConfigLayout ar_cfg{};
    if (cfg) {
        ar_cfg = *cfg;
    } else {
        ar_cfg.FontDataOwnedByAtlas = true;
        ar_cfg.OversampleH = 1;
        ar_cfg.OversampleV = 1;
        ar_cfg.GlyphMaxAdvanceX = FLT_MAX;
        ar_cfg.RasterizerMultiply = 1.0f;
        ar_cfg.EllipsisChar = 0xFFFF;
    }
    ar_cfg.FontData = nullptr;
    ar_cfg.FontDataSize = 0;
    ar_cfg.FontNo = 0;
    ar_cfg.GlyphRanges = nullptr;
    ar_cfg.MergeMode = true;
    std::memset(ar_cfg.Name, 0, sizeof(ar_cfg.Name));
    ar_cfg.DstFont = nullptr;

    float scaled_size = size_pixels * g_cfg.font_scale;
    in_arabic_merge = true;
    void* merged = g_orig_AddFontFromFileTTF(atlas, ar_font.c_str(), scaled_size, &ar_cfg, kArabicRanges);
    in_arabic_merge = false;
    log_msg("Merged Arabic font %s (base=%s size=%.1f -> %.1f) -> %p", ar_font.c_str(), filename, size_pixels, scaled_size, merged);
    return font;
}

ImVec2Hook* __fastcall Hook_CalcTextSizeA(
    void* font, ImVec2Hook* out_ret, float size, float max_width, float wrap_width,
    const char* text_begin, const char* text_end, const char** remaining)
{
    if (g_cfg.bidi_shaping && text_begin && contains_arabic_utf8(text_begin, text_end)) {
        thread_local std::string buf;
        buf = shape_and_reorder_for_imgui(text_begin, text_end);
        const char* dummy_rem = nullptr;
        const char** rem_ptr = remaining ? &dummy_rem : nullptr;
        ImVec2Hook* r = g_orig_CalcTextSizeA(font, out_ret, size, max_width, wrap_width, buf.data(), buf.data() + buf.size(), rem_ptr);
        if (remaining) {
            if (!text_end) text_end = text_begin + std::strlen(text_begin);
            *remaining = (dummy_rem >= buf.data() + buf.size()) ? text_end : text_begin;
        }
        return r;
    }
    return g_orig_CalcTextSizeA(font, out_ret, size, max_width, wrap_width, text_begin, text_end, remaining);
}

void __fastcall Hook_RenderText(
    void* font, void* draw_list, float size, uint64_t pos_packed, uint32_t col,
    const void* clip_rect, const char* text_begin, const char* text_end, float wrap_width, bool cpu_fine_clip)
{
    if (g_cfg.bidi_shaping && text_begin && contains_arabic_utf8(text_begin, text_end)) {
        thread_local std::string buf;
        buf = shape_and_reorder_for_imgui(text_begin, text_end);
        g_orig_RenderText(font, draw_list, size, pos_packed, col, clip_rect, buf.data(), buf.data() + buf.size(), wrap_width, cpu_fine_clip);
        return;
    }
    g_orig_RenderText(font, draw_list, size, pos_packed, col, clip_rect, text_begin, text_end, wrap_width, cpu_fine_clip);
}

// Check if MSVC std::wstring inside wxString holds L"en_US"
bool wxstring_equals_en_us(const void* wxstr) {
    // wxString has m_impl (std::wstring) at offset 0 on Windows wxUSE_STL / wxUSE_UNICODE_UTF8=0
    // In MSVC x64 std::wstring: [0..15] buf/ptr, [16] size, [24] capacity
    const auto* w = reinterpret_cast<const uint8_t*>(wxstr);
    size_t len = *reinterpret_cast<const size_t*>(w + 0x10);
    if (len != 5) return false;
    size_t cap = *reinterpret_cast<const size_t*>(w + 0x18);
    const wchar_t* ptr = (cap >= 8) ? *reinterpret_cast<const wchar_t* const*>(w) : reinterpret_cast<const wchar_t*>(w);
    return ptr && std::wmemcmp(ptr, L"en_US", 5) == 0;
}

void* __fastcall Hook_CurrentLangSafe(void* this_app, void* out_wxstr) {
    void* ret = g_orig_CurrentLangSafe(this_app, out_wxstr);
    if (g_arabic_active && g_WxStringAssign && ret && wxstring_equals_en_us(ret)) {
        g_WxStringAssign(ret, "ar");
    }
    return ret;
}

// Hook ImGuiWrapper::set_language or track active language by checking BambuStudio.conf / wxLANGUAGE_ARABIC
// Even cleaner: hook GUI_App::load_language or read wxLanguageInfo / set g_arabic_active when AddCatalog("BambuStudio") or set_language("ar") runs!
using SetLanguage_t = void(__fastcall*)(void* imgui_wrapper, const void* std_string_ptr);
SetLanguage_t g_orig_SetLanguage = nullptr;

std::string read_msvc_std_string(const void* s_ptr) {
    if (!s_ptr) return {};
    const auto* raw = reinterpret_cast<const uint8_t*>(s_ptr);
    size_t len = *reinterpret_cast<const size_t*>(raw + 0x10);
    size_t cap = *reinterpret_cast<const size_t*>(raw + 0x18);
    if (len > 64) return {};
    const char* data = (cap >= 16) ? *reinterpret_cast<const char* const*>(raw) : reinterpret_cast<const char*>(raw);
    return data ? std::string(data, len) : std::string();
}

void __fastcall Hook_ImGuiSetLanguage(void* imgui_wrapper, const void* std_string_ptr) {
    std::string language = read_msvc_std_string(std_string_ptr);
    g_arabic_active = (language == "ar" || language.rfind("ar_", 0) == 0);
    log_msg("ImGuiWrapper::set_language('%s') -> g_arabic_active=%d", language.c_str(), g_arabic_active ? 1 : 0);
    g_orig_SetLanguage(imgui_wrapper, std_string_ptr);
}

struct VecInt32 {
    int32_t* first;
    int32_t* last;
    int32_t* end;
};

bool append_arabic_to_vec(VecInt32* vec, int32_t ar_lang_id) {
    if (!vec || !vec->first || vec->last <= vec->first) return false;
    size_t count = static_cast<size_t>(vec->last - vec->first);
    for (size_t i = 0; i < count; ++i) {
        if (vec->first[i] == ar_lang_id) return true; // already present
    }
    auto* new_buf = static_cast<int32_t*>(HeapAlloc(GetProcessHeap(), 0, (count + 1) * sizeof(int32_t)));
    if (!new_buf) return false;
    std::memcpy(new_buf, vec->first, count * sizeof(int32_t));
    new_buf[count] = ar_lang_id;
    vec->first = new_buf;
    vec->last = new_buf + count + 1;
    vec->end = new_buf + count + 1;
    return true;
}

bool setup_language_support(const ModuleLayout& m) {
    uint32_t gs_rva = find_string_rva(m, "General Settings");
    auto xrefs = find_lea_xrefs(m, gs_rva);
    if (xrefs.empty()) {
        log_msg("Failed to find 'General Settings' XREF");
        return false;
    }

    const IMAGE_RUNTIME_FUNCTION_ENTRY* pref_fn = nullptr;
    VecInt32* prefs_vec = nullptr;
    uint32_t sar_rva = 0;
    const uint8_t* p = m.base;
    for (uint32_t xr : xrefs) {
        const IMAGE_RUNTIME_FUNCTION_ENTRY* cand_fn = get_top_function(m, xr);
        if (!cand_fn) continue;
        // Find: mov rdx, [rip+disp]; mov rcx, [rip+disp]; sub rdx, rcx; sar rdx, 2
        for (uint32_t rva = cand_fn->BeginAddress; rva + 20 < cand_fn->EndAddress; ++rva) {
            if (p[rva] == 0x48 && p[rva + 1] == 0x8B && p[rva + 2] == 0x15 &&
                p[rva + 7] == 0x48 && p[rva + 8] == 0x8B && p[rva + 9] == 0x0D) {
                for (uint32_t k = rva + 14; k + 4 <= rva + 28 && k + 4 <= cand_fn->EndAddress; ++k) {
                    if (p[k] == 0x48 && p[k + 1] == 0xC1 && p[k + 2] == 0xFA && p[k + 3] == 0x02) {
                        int32_t d_last = 0, d_first = 0;
                        std::memcpy(&d_last, p + rva + 3, 4);
                        std::memcpy(&d_first, p + rva + 10, 4);
                        uint32_t addr_last = rva + 7 + d_last;
                        uint32_t addr_first = rva + 14 + d_first;
                        if (addr_last == addr_first + 8) {
                            pref_fn = cand_fn;
                            prefs_vec = reinterpret_cast<VecInt32*>(const_cast<uint8_t*>(p + addr_first));
                            sar_rva = k;
                            break;
                        }
                    }
                }
                if (prefs_vec) break;
            }
        }
        if (prefs_vec) break;
    }
    if (!pref_fn) return false;
    log_msg("PreferencesDialog::create_general_tab: 0x%x - 0x%x", pref_fn->BeginAddress, pref_fn->EndAddress);

    if (!prefs_vec || !prefs_vec->first || prefs_vec->last <= prefs_vec->first) {
        log_msg("Failed to locate Preferences s_supported_languages vector");
        return false;
    }
    size_t vec_count = static_cast<size_t>(prefs_vec->last - prefs_vec->first);
    log_msg("Found prefs s_supported_languages (%zu entries) at RVA 0x%zx",
            vec_count, reinterpret_cast<const uint8_t*>(prefs_vec) - m.base);

    // Find wxLocale::GetLanguageInfo right after sar_rva
    for (uint32_t rva = sar_rva; rva + 32 < pref_fn->EndAddress; ++rva) {
        if (p[rva] == 0xE8) {
            int32_t disp = 0;
            std::memcpy(&disp, p + rva + 1, 4);
            uint32_t target = rva + 5 + disp;
            g_GetLanguageInfo = reinterpret_cast<GetLanguageInfo_t>(const_cast<uint8_t*>(p + target));
            log_msg("Found wxLocale::GetLanguageInfo at RVA 0x%x", target);
            break;
        }
    }
    if (!g_GetLanguageInfo) {
        log_msg("Failed to find wxLocale::GetLanguageInfo");
        return false;
    }

    // wxLANGUAGE_ARABIC == 7; verify via GetLanguageInfo(7)
    constexpr int kWxLanguageArabic = 7;
    void* ar_info = g_GetLanguageInfo(kWxLanguageArabic);
    if (!ar_info || *reinterpret_cast<int*>(ar_info) != kWxLanguageArabic) {
        log_msg("GetLanguageInfo(7) verification failed: %p", ar_info);
        return false;
    }
    // Patch LayoutDirection (+0x70) from wxLayout_RightToLeft (2) -> wxLayout_LeftToRight (1)
    // This allows GUI_App::load_language to load Arabic without rejecting RTL or mirroring OpenGL/custom widgets.
    int* layout_dir = reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(ar_info) + 0x70);
    log_msg("wxLANGUAGE_ARABIC LayoutDirection was %d -> setting to 1 (LTR frame, native RTL text)", *layout_dir);
    *layout_dir = 1;

    // Also clear RTL flag on regional Arabic variants (7..28) just in case OS locale is ar_SA / ar_EG etc.
    for (int id = 7; id <= 30; ++id) {
        void* info = g_GetLanguageInfo(id);
        if (info && *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x70) == 2) {
            // Check if Description or CanonicalName starts with "ar" or "Arabic"
            // Safer: only patch IDs 7..25 where WinLang (at +0x38) == 1 (LANG_ARABIC)
            int win_lang = *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x38);
            if (win_lang == 1) {
                *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x70) = 1;
            }
        }
    }

    // Snapshot original elements before mutating prefs_vec, then find GUI_App's copy in .data!
    std::vector<int32_t> snapshot(prefs_vec->first, prefs_vec->last);
    std::vector<VecInt32*> matching_vecs;
    if (m.data.va && m.data.vsize >= sizeof(VecInt32)) {
        for (uint32_t off = 0; off + sizeof(VecInt32) <= m.data.vsize; off += 8) {
            auto* cand = reinterpret_cast<VecInt32*>(const_cast<uint8_t*>(m.base + m.data.va + off));
            if (cand->last > cand->first &&
                static_cast<size_t>(cand->last - cand->first) == snapshot.size() &&
                reinterpret_cast<uintptr_t>(cand->first) > 0x10000 &&
                cand->end >= cand->last) {
                // Probe safely with IsBadReadPtr-free VirtualQuery check or compare if reasonable heap ptr
                MEMORY_BASIC_INFORMATION mbi{};
                uintptr_t ptr_addr = reinterpret_cast<uintptr_t>(cand->first);
                size_t byte_len = snapshot.size() * sizeof(int32_t);
                if (VirtualQuery(cand->first, &mbi, sizeof(mbi)) &&
                    mbi.State == MEM_COMMIT &&
                    (mbi.Protect & (PAGE_READONLY | PAGE_READWRITE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE)) &&
                    ptr_addr >= reinterpret_cast<uintptr_t>(mbi.BaseAddress) &&
                    ptr_addr + byte_len <= reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize) {
                    if (std::memcmp(cand->first, snapshot.data(), byte_len) == 0) {
                        matching_vecs.push_back(cand);
                    }
                }
            }
        }
    }

    log_msg("Found %zu matching s_supported_languages vectors in .data", matching_vecs.size());
    for (auto* v : matching_vecs) {
        append_arabic_to_vec(v, kWxLanguageArabic);
    }
    return !matching_vecs.empty();
}

uint32_t find_add_font_rva(const ModuleLayout& m, uint32_t hint_near_rva) {
    auto is_valid_text_rva = [&](uint32_t rva) -> bool {
        return rva >= m.text.va && rva + 8 < m.text.va + m.text.vsize;
    };

    auto collect_calls_after_string = [&](const char* str) -> std::vector<uint32_t> {
        std::vector<uint32_t> targets;
        uint32_t srva = find_string_rva(m, str);
        auto xrefs = find_lea_xrefs(m, srva);
        for (uint32_t xr : xrefs) {
            for (uint32_t r = xr; r < xr + 0x160 && r + 5 <= m.text.va + m.text.vsize; ++r) {
                if (m.base[r] == 0xE8) {
                    int32_t disp = 0;
                    std::memcpy(&disp, m.base + r + 1, 4);
                    uint32_t t = r + 5 + disp;
                    if (is_valid_text_rva(t)) targets.push_back(t);
                }
            }
        }
        return targets;
    };

    // Strategy 1: Scan forward from font string XREFs for xmm2 float argument + call rel32 (movaps or movss)
    for (const char* fname : {"HarmonyOS_Sans_SC_Regular.ttf", "HarmonyOS_Sans_SC_Bold.ttf", "NanumGothic-Regular.ttf"}) {
        uint32_t harm_rva = find_string_rva(m, fname);
        auto harm_xrefs = find_lea_xrefs(m, harm_rva);
        for (uint32_t xr : harm_xrefs) {
            for (uint32_t r = xr; r < xr + 0x160 && r + 12 < m.text.va + m.text.vsize; ++r) {
                bool is_xmm2_movaps = (m.base[r] == 0x0F && m.base[r + 1] == 0x28 && (m.base[r + 2] & 0xF8) == 0xD0);
                // F3 0F 10 modrm (movss xmm2, ...) or F3 4? 0F 10 modrm where reg field == 2 ((modrm & 0x38) == 0x10)
                bool is_xmm2_movss = (m.base[r] == 0xF3 && m.base[r + 1] == 0x0F && m.base[r + 2] == 0x10 && ((m.base[r + 3] & 0x38) == 0x10)) ||
                                     (m.base[r] == 0xF3 && (m.base[r + 1] & 0xF0) == 0x40 && m.base[r + 2] == 0x0F && m.base[r + 3] == 0x10 && ((m.base[r + 4] & 0x38) == 0x10));
                if (is_xmm2_movaps || is_xmm2_movss) {
                    for (uint32_t k = r + 3; k < r + 24 && k + 5 <= m.text.va + m.text.vsize; ++k) {
                        if (m.base[k] == 0xE8) {
                            int32_t disp = 0;
                            std::memcpy(&disp, m.base + k + 1, 4);
                            uint32_t t = k + 5 + disp;
                            if (is_valid_text_rva(t) && lookup_rf(m, t) != nullptr) {
                                return t;
                            }
                        }
                    }
                }
            }
        }
    }

    // Strategy 2 (Opcode-agnostic fallback): intersection of call targets after Regular + Bold + NanumGothic
    auto reg_calls = collect_calls_after_string("HarmonyOS_Sans_SC_Regular.ttf");
    auto bold_calls = collect_calls_after_string("HarmonyOS_Sans_SC_Bold.ttf");
    auto nan_calls = collect_calls_after_string("NanumGothic-Regular.ttf");
    uint32_t best = 0;
    uint32_t best_dist = UINT32_MAX;
    for (uint32_t t : reg_calls) {
        const auto* rf = lookup_rf(m, t);
        if (!rf || (rf->EndAddress - rf->BeginAddress) < 0x45) continue;
        bool in_bold = std::find(bold_calls.begin(), bold_calls.end(), t) != bold_calls.end();
        bool in_nan = std::find(nan_calls.begin(), nan_calls.end(), t) != nan_calls.end();
        if (in_bold && in_nan) {
            if (hint_near_rva) {
                uint32_t dist = (t > hint_near_rva) ? (t - hint_near_rva) : (hint_near_rva - t);
                if (dist < best_dist) {
                    best_dist = dist;
                    best = t;
                }
            } else {
                best = t;
            }
        }
    }
    return best;
}

bool setup_imgui_hooks(const ModuleLayout& m) {
    bool any_hooked = false;

    // 1. Find ImFont::CalcWordWrapPositionA via unique 64-bit wordwrap mask 0x8800500600000000
    static const uint8_t kWrapMask[8] = {0x00, 0x00, 0x00, 0x00, 0x06, 0x50, 0x00, 0x88};
    uint32_t mask_rva = 0;
    const uint8_t* tp = m.base + m.text.va;
    for (uint32_t i = 0; i + 8 <= m.text.vsize; ++i) {
        if (tp[i] == 0x00 && tp[i + 4] == 0x06 && std::memcmp(tp + i, kWrapMask, 8) == 0) {
            mask_rva = m.text.va + i;
            break;
        }
    }
    uint32_t wrap_rva = 0;
    uint32_t calc_rva = 0;
    uint32_t render_rva = 0;
    if (mask_rva) {
        const auto* wrap_fn = get_top_function(m, mask_rva);
        if (wrap_fn) {
            wrap_rva = wrap_fn->BeginAddress;
            log_msg("ImFont::CalcWordWrapPositionA: 0x%x", wrap_rva);
            auto callers = find_call_xrefs(m, wrap_rva);
            std::vector<uint32_t> unique_fns;
            for (uint32_t crva : callers) {
                const auto* cfn = get_top_function(m, crva);
                if (!cfn) continue;
                if (std::find(unique_fns.begin(), unique_fns.end(), cfn->BeginAddress) == unique_fns.end()) {
                    unique_fns.push_back(cfn->BeginAddress);
                }
            }
            auto has_10000 = [&](uint32_t b) {
                for (uint32_t r = b; r + 5 < b + 0x800 && r + 5 < m.text.va + m.text.vsize; ++r) {
                    if (m.base[r] == 0x3D && m.base[r + 1] == 0x10 && m.base[r + 2] == 0x27 &&
                        m.base[r + 3] == 0x00 && m.base[r + 4] == 0x00) {
                        return true;
                    }
                }
                return false;
            };
            for (uint32_t b : unique_fns) {
                if (has_10000(b)) {
                    if (!render_rva) render_rva = b;
                } else {
                    if (!calc_rva) calc_rva = b;
                }
            }
            log_msg("CalcWordWrap callers=%zu unique=%zu -> CalcTextSizeA=0x%x RenderText=0x%x",
                    callers.size(), unique_fns.size(), calc_rva, render_rva);
        }
    } else {
        log_msg("Warning: CalcWordWrapPositionA mask not found");
    }

    // 2. Independently locate ImFontAtlas::AddFontFromFileTTF so font merging always hooks
    uint32_t add_font_rva = find_add_font_rva(m, wrap_rva);
    log_msg("ImFontAtlas::AddFontFromFileTTF: 0x%x", add_font_rva);

    if (add_font_rva) {
        void* pAddFont = const_cast<uint8_t*>(m.base + add_font_rva);
        if (MH_CreateHook(pAddFont, reinterpret_cast<void*>(&Hook_AddFontFromFileTTF), reinterpret_cast<void**>(&g_orig_AddFontFromFileTTF)) == MH_OK) {
            any_hooked = true;
        } else {
            log_msg("MH_CreateHook failed for AddFontFromFileTTF");
        }
    }
    if (calc_rva) {
        void* pCalc = const_cast<uint8_t*>(m.base + calc_rva);
        if (MH_CreateHook(pCalc, reinterpret_cast<void*>(&Hook_CalcTextSizeA), reinterpret_cast<void**>(&g_orig_CalcTextSizeA)) != MH_OK) {
            log_msg("MH_CreateHook failed for CalcTextSizeA");
        }
    }
    if (render_rva) {
        void* pRender = const_cast<uint8_t*>(m.base + render_rva);
        if (MH_CreateHook(pRender, reinterpret_cast<void*>(&Hook_RenderText), reinterpret_cast<void**>(&g_orig_RenderText)) != MH_OK) {
            log_msg("MH_CreateHook failed for RenderText");
        }
    }
    return any_hooked;
}

void setup_language_code_hooks(const ModuleLayout& m) {
    // 1. Hook GUI_App::current_language_code_safe via "th_TH" XREF
    uint32_t th_rva = find_string_rva(m, "th_TH");
    auto th_xrefs = find_lea_xrefs(m, th_rva);
    if (!th_xrefs.empty()) {
        const auto* fn = get_top_function(m, th_xrefs[0]);
        uint32_t en_us_rva = find_string_rva(m, "en_US");
        auto en_xrefs = find_lea_xrefs(m, en_us_rva);
        for (uint32_t xr : en_xrefs) {
            if (xr >= fn->BeginAddress && xr < fn->EndAddress + 0x800) {
                for (uint32_t k = xr + 7; k < xr + 24; ++k) {
                    if (m.base[k] == 0xE8) {
                        int32_t disp = 0;
                        std::memcpy(&disp, m.base + k + 1, 4);
                        g_WxStringAssign = reinterpret_cast<WxStringAssign_t>(const_cast<uint8_t*>(m.base + k + 5 + disp));
                        break;
                    }
                }
                if (g_WxStringAssign) break;
            }
        }
        if (fn && g_WxStringAssign) {
            void* target = const_cast<uint8_t*>(m.base + fn->BeginAddress);
            if (MH_CreateHook(target, reinterpret_cast<void*>(&Hook_CurrentLangSafe), reinterpret_cast<void**>(&g_orig_CurrentLangSafe)) == MH_OK) {
                log_msg("Hooked GUI_App::current_language_code_safe at 0x%x", fn->BeginAddress);
            }
        }
    }

    // 2. Hook ImGuiWrapper::set_language via call inside GUI_App::load_language after "Switching wxLocales to %1%"
    uint32_t sw_rva = find_string_rva(m, "Switching wxLocales to %1%");
    auto sw_xrefs = find_lea_xrefs(m, sw_rva);
    if (!sw_xrefs.empty()) {
        const auto* load_fn = get_top_function(m, sw_xrefs[0]);
        if (load_fn) {
            // Find the call right before `"*"` (`_L("*")`) or right after AddCatalog
            // Actually, in load_language, `m_imgui->set_language(...)` is called right after `AddCatalog`,
            // which is the call taking `into_u8(...)`! Even simpler: look for `ImGuiWrapper::set_language`
            // by checking the `ImGuiWrapper` function that contains `"ja"` or `GetGlyphRangesThai`!
            // Let's check for `0x1EA0` (Vietnamese glyph range) in `.rdata` or `0x0E00` in `.rdata`?
            // Even easier: read `app_config` / `Switching wxLocales to %1%` -> or look at `NotoSansThai-Regular.ttf`?
            // Wait: in `ImGuiWrapper::set_language`, `ranges_vietnamese` has `0x1EA0` and `ranges_greek` has `0x0370`!
            // Let's search `.rdata` for the 16-bit sequence `0x0370, 0x03FF, 0x2000, 0x206F` (unique to ranges_greek in set_language)!
            static const uint16_t kGreekSeq[] = {0x0370, 0x03FF, 0x2000, 0x206F};
            uint32_t greek_rva = 0;
            for (const auto& s : m.ro_sections) {
                if (s.vsize < sizeof(kGreekSeq)) continue;
                for (uint32_t off = 0; off + sizeof(kGreekSeq) <= s.vsize; off += 2) {
                    if (std::memcmp(m.base + s.va + off, kGreekSeq, sizeof(kGreekSeq)) == 0) {
                        greek_rva = s.va + off;
                        break;
                    }
                }
                if (greek_rva) break;
            }
            if (greek_rva) {
                // ranges_greek starts 12 bytes earlier (0x0020, 0x00FF, 0x0100, 0x017F, 0x0180, 0x024F)
                for (uint32_t back = 0; back <= 16; back += 2) {
                    auto gxrefs = find_lea_xrefs(m, greek_rva - back);
                    if (!gxrefs.empty()) {
                        const auto* setlang_fn = get_top_function(m, gxrefs[0]);
                        if (setlang_fn) {
                            void* target = const_cast<uint8_t*>(m.base + setlang_fn->BeginAddress);
                            if (MH_CreateHook(target, reinterpret_cast<void*>(&Hook_ImGuiSetLanguage), reinterpret_cast<void**>(&g_orig_SetLanguage)) == MH_OK) {
                                log_msg("Hooked ImGuiWrapper::set_language at 0x%x", setlang_fn->BeginAddress);
                            }
                        }
                        break;
                    }
                }
            }
        }
    }
}

} // namespace

void install_runtime_hooks(HMODULE bambu_dll) {
    wchar_t exe_w[MAX_PATH] = {};
    std::wstring exe_dir_w;
    DWORD n = GetModuleFileNameW(nullptr, exe_w, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        std::wstring full(exe_w, n);
        size_t pos = full.find_last_of(L"\\/");
        if (pos != std::wstring::npos) {
            exe_dir_w = full.substr(0, pos);
            g_exe_dir = wide_to_utf8(exe_dir_w);
        }
    }

    load_addon_config(exe_dir_w);
    if (!g_cfg.enabled) {
        return;
    }

    log_msg("BambuStudio-Arabic runtime hook initializing (base=%p, scale=%.2f, bidi=%d)...",
            bambu_dll, g_cfg.font_scale, g_cfg.bidi_shaping ? 1 : 0);

    ModuleLayout m;
    if (!parse_module(bambu_dll, m)) {
        log_msg("Failed to parse BambuStudio.dll PE headers");
        return;
    }

    if (MH_Initialize() != MH_OK) {
        log_msg("MH_Initialize failed");
        return;
    }

    bool ok_lang = setup_language_support(m);
    bool ok_imgui = setup_imgui_hooks(m);
    setup_language_code_hooks(m);

    if (MH_EnableHook(MH_ALL_HOOKS) != MH_OK) {
        log_msg("MH_EnableHook failed");
        return;
    }
    log_msg("Hooks installed: lang=%d imgui=%d", ok_lang ? 1 : 0, ok_imgui ? 1 : 0);
}

} // namespace bambu_ar
