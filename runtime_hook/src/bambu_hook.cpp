#include "bambu_hook.hpp"
#include "arabic_shaper.hpp"
#include "hook_discovery.hpp"
#include "hook_group.hpp"
#include "native_fonts.hpp"
#include "../third_party/minhook/MinHook.h"

#include <algorithm>
#include <cctype>
#include <cfloat>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <share.h>
#include <string>
#include <vector>

namespace bambu_ar {

namespace {

struct AddonConfig {
    bool enabled = true;
    bool logging = false;
    bool bidi_shaping = true;
    float font_scale = 1.10f;
    bool native_fonts = true;
    float native_min_points = 12.0f;
    std::string font_regular; // filename in resources/fonts or Windows/Fonts, or full path
    std::string font_bold;
};

AddonConfig g_cfg;
FILE* g_log_file = nullptr;
std::mutex g_log_mutex;

struct RuntimeCapabilities {
    bool language = false;
    bool ui = false;
    bool native_fonts = false;
    bool text_tool = false;
    bool hooks_enabled = false;
    bool rollback_failed = false;
};
RuntimeCapabilities g_capabilities;
std::mutex g_status_mutex;

// Minimal capability report, independent of optional text/path diagnostic logging.
// No document text, account data, custom terminology, or filesystem paths are saved.
void write_runtime_status(HMODULE bambu) {
    std::lock_guard<std::mutex> status_lock(g_status_mutex);
    wchar_t appdata[32768] = {};
    DWORD n = GetEnvironmentVariableW(L"APPDATA", appdata, 32768);
    if (!n || n >= 32768) return;
    std::wstring dir = std::wstring(appdata) + L"\\BambuStudio";
    CreateDirectoryW(dir.c_str(), nullptr);
    std::wstring dest = dir + L"\\arabic_runtime_status.ini";
    std::wstring temp = dest + L"." + std::to_wstring(GetCurrentProcessId()) + L".tmp";
    DWORD timestamp = 0, image_size = 0;
    if (bambu) {
        const auto* base = reinterpret_cast<const uint8_t*>(bambu);
        const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
        const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
        timestamp = nt->FileHeader.TimeDateStamp;
        image_size = nt->OptionalHeader.SizeOfImage;
    }
    FILETIME time{};
    GetSystemTimeAsFileTime(&time);
    ULARGE_INTEGER ticks{}; ticks.LowPart = time.dwLowDateTime; ticks.HighPart = time.dwHighDateTime;
    FILE* file = nullptr;
    if (_wfopen_s(&file, temp.c_str(), L"wb") != 0 || !file) return;
    std::fprintf(file,
        "schema_version=1\naddon_version=1.3.4-local\nprocess_id=%lu\ntime_utc_filetime=%llu\n"
        "module_timestamp=%lu\nmodule_size=%lu\nenabled=%d\nhooks_enabled=%d\n"
        "language_support=%d\nui_shaping=%d\ntext_tool=%d\nnative_fonts=%d\nnative_font_replacements=%llu\nnative_dialog_reflows=%llu\n",
        GetCurrentProcessId(), static_cast<unsigned long long>(ticks.QuadPart), timestamp, image_size,
        g_cfg.enabled ? 1 : 0, g_capabilities.hooks_enabled ? 1 : 0,
        g_capabilities.language ? 1 : 0, g_capabilities.ui ? 1 : 0, g_capabilities.text_tool ? 1 : 0,
        g_capabilities.native_fonts && native_fonts_requested() ? 1 : 0,
        static_cast<unsigned long long>(native_font_replacements()), static_cast<unsigned long long>(native_dialog_reflows()));
    std::fclose(file);
    if (!MoveFileExW(temp.c_str(), dest.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) DeleteFileW(temp.c_str());
}

bool install_hook_group(const HookRequest* requests, size_t count) {
    auto result = create_hook_group(requests, count,
        [](const HookRequest& request) {
            return MH_CreateHook(request.target, request.detour, request.original) == MH_OK;
        }, [](void* target) { return MH_RemoveHook(target) == MH_OK; });
    if (result == HookGroupResult::rollback_failed) g_capabilities.rollback_failed = true;
    return result == HookGroupResult::installed;
}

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
        else if (k == "native_fonts") cfg.native_fonts = (v != "0" && v != "false");
        else if (k == "native_min_points") {
            float value = static_cast<float>(std::atof(v.c_str()));
            if (value >= 9.0f && value <= 18.0f) cfg.native_min_points = value;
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
    std::lock_guard<std::mutex> log_lock(g_log_mutex);
    if (!g_log_file) {
        std::wstring appdata = get_appdata_w();
        if (!appdata.empty()) {
            std::wstring path = appdata + L"\\BambuStudio\\arabic_hook.log";
            g_log_file = _wfsopen(path.c_str(), L"w", _SH_DENYNO);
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
using AddFontFromMemoryTTF_t = void*(__fastcall*)(void* atlas, void* font_data, int font_data_size, float size_pixels, const ImFontConfigLayout* cfg, const uint16_t* ranges);
using CalcTextSizeA_t = ImVec2Hook*(__fastcall*)(void* font, ImVec2Hook* out_ret, float size, float max_width, float wrap_width, const char* text_begin, const char* text_end, const char** remaining);
using RenderText_t = void(__fastcall*)(void* font, void* draw_list, float size, uint64_t pos_packed, uint32_t col, const void* clip_rect, const char* text_begin, const char* text_end, float wrap_width, bool cpu_fine_clip);
using GetLanguageInfo_t = void*(__fastcall*)(int lang);
using WxStringAssign_t = void*(__fastcall*)(void* wxstr, const char* cstr);
using Text2VShapes_t = void(__fastcall*)(void* shape, void* font_file, const std::wstring* text_w, const void* fp, double scale, const void* was_canceled, const void* ft_fn);
using CreateAllCharMesh_t = void(__fastcall*)(void* input, void* result, void* text_cursors, void* shape);
using TextDataGetCfg_t = void*(__fastcall*)(void* this_obj, void* out_cfg);
using StdStringAssign_t = void*(__fastcall*)(void* std_str, const char* ptr, size_t len);

AddFontFromFileTTF_t g_orig_AddFontFromFileTTF = nullptr;
AddFontFromMemoryTTF_t g_orig_AddFontFromMemoryTTF = nullptr;
CalcTextSizeA_t g_orig_CalcTextSizeA = nullptr;
RenderText_t g_orig_RenderText = nullptr;
GetLanguageInfo_t g_GetLanguageInfo = nullptr;
WxStringAssign_t g_WxStringAssign = nullptr;
Text2VShapes_t g_orig_Text2VShapes = nullptr;
CreateAllCharMesh_t g_orig_CreateAllCharMesh = nullptr;
TextDataGetCfg_t g_orig_TextDataGetCfg = nullptr;
StdStringAssign_t g_StdStringAssign = nullptr;
uint32_t g_text_cfg_text_offset = 0;
thread_local bool t_in_create_all_char_mesh = false;
std::mutex g_ranges_mutex;
std::deque<std::vector<uint16_t>> g_persistent_ranges;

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

thread_local bool in_arabic_merge = false;

void* __fastcall Hook_AddFontFromFileTTF(void* atlas, const char* filename, float size_pixels, const ImFontConfigLayout* cfg, const uint16_t* ranges) {
    void* font = g_orig_AddFontFromFileTTF(atlas, filename, size_pixels, cfg, ranges);
    if (!font || !filename) return font;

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

bool ranges_overlap_arabic(const uint16_t* ranges) {
    if (!ranges) return false;
    for (size_t i = 0; i < 4096 && ranges[i] != 0; i += 2) {
        uint16_t a = ranges[i];
        uint16_t b = ranges[i + 1];
        if (b == 0) break;
        if ((b >= 0x0600 && a <= 0x06FF) || (b >= 0xFB50 && a <= 0xFEFF)) {
            return true;
        }
    }
    return false;
}

const uint16_t* extend_ranges_for_arabic(const uint16_t* orig) {
    std::vector<uint16_t> ext;
    if (orig) {
        for (size_t i = 0; i < 4096 && orig[i] != 0; i += 2) {
            uint16_t a = orig[i];
            uint16_t b = orig[i + 1];
            if (b == 0) break;
            ext.push_back(a);
            ext.push_back(b);
        }
    }
    static const uint16_t kExtra[] = {
        0x0600, 0x06FF,
        0x0750, 0x077F,
        0x08A0, 0x08FF,
        0x200C, 0x200F,
        0xFB50, 0xFDFF,
        0xFE70, 0xFEFF,
    };
    ext.insert(ext.end(), std::begin(kExtra), std::end(kExtra));
    ext.push_back(0);
    std::lock_guard<std::mutex> lk(g_ranges_mutex);
    // ImGui retains these pointers until atlas build/rebuild. Cache identical
    // ranges, and never evict a vector while an atlas may still reference it.
    for (const auto& cached : g_persistent_ranges) if (cached == ext) return cached.data();
    g_persistent_ranges.push_back(std::move(ext));
    return g_persistent_ranges.back().data();
}

void* __fastcall Hook_AddFontFromMemoryTTF(
    void* atlas, void* font_data, int font_data_size, float size_pixels,
    const ImFontConfigLayout* cfg, const uint16_t* ranges)
{
    bool has_ar = g_cfg.enabled && g_cfg.bidi_shaping && ranges_overlap_arabic(ranges);
    const uint16_t* use_ranges = has_ar ? extend_ranges_for_arabic(ranges) : ranges;
    ImFontConfigLayout cfg_copy{};
    const ImFontConfigLayout* use_cfg = cfg;
    if (has_ar && cfg) {
        cfg_copy = *cfg;
        cfg_copy.GlyphRanges = use_ranges;
        use_cfg = &cfg_copy;
    }

    void* font = g_orig_AddFontFromMemoryTTF(atlas, font_data, font_data_size, size_pixels, use_cfg, use_ranges);
    if (has_ar && font && g_orig_AddFontFromFileTTF && (!cfg || !cfg->MergeMode)) {
        std::string fallback_font = find_arabic_font_for(nullptr);
        if (!fallback_font.empty()) {
            static const uint16_t kFallbackRanges[] = {
                0x0600, 0x06FF,
                0x0750, 0x077F,
                0x08A0, 0x08FF,
                0x200C, 0x200F,
                0xFB50, 0xFDFF,
                0xFE70, 0xFEFF,
                0
            };
            ImFontConfigLayout fb_cfg{};
            if (cfg) {
                fb_cfg = *cfg;
            } else {
                fb_cfg.FontDataOwnedByAtlas = true;
                fb_cfg.OversampleH = 1;
                fb_cfg.OversampleV = 1;
                fb_cfg.GlyphMaxAdvanceX = FLT_MAX;
                fb_cfg.RasterizerMultiply = 1.0f;
                fb_cfg.EllipsisChar = 0xFFFF;
            }
            fb_cfg.FontData = nullptr;
            fb_cfg.FontDataSize = 0;
            fb_cfg.FontNo = 0;
            fb_cfg.GlyphRanges = nullptr;
            fb_cfg.MergeMode = true;
            std::memset(fb_cfg.Name, 0, sizeof(fb_cfg.Name));
            fb_cfg.DstFont = nullptr;

            in_arabic_merge = true;
            g_orig_AddFontFromFileTTF(atlas, fallback_font.c_str(), size_pixels, &fb_cfg, kFallbackRanges);
            in_arabic_merge = false;
            log_msg("Extended 3D Text ImGui font (size=%.1f) with Arabic Presentation Forms + fallback %s", size_pixels, fallback_font.c_str());
        }
    }
    return font;
}

bool contains_arabic_wide(const std::wstring& w) {
    for (wchar_t ch : w) {
        if ((ch >= 0x0600 && ch <= 0x06FF) || (ch >= 0x0750 && ch <= 0x077F) || (ch >= 0x08A0 && ch <= 0x08FF)) {
            return true;
        }
    }
    return false;
}

void __fastcall Hook_Text2VShapes(
    void* shape, void* font_file, const std::wstring* text_w, const void* fp,
    double scale, const void* was_canceled, const void* ft_fn)
{
    if (g_cfg.enabled && g_cfg.bidi_shaping && text_w && contains_arabic_wide(*text_w)) {
        std::string u8 = wide_to_utf8(*text_w);
        if (!u8.empty()) {
            std::string shaped_u8 = shape_and_reorder_text(u8.data(), u8.data() + u8.size(), false);
            std::wstring shaped_w = utf8_to_wide(shaped_u8);
            if (!shaped_w.empty()) {
                log_msg("Shaped 3D text (len=%zu -> %zu) for Emboss::text2vshapes", text_w->size(), shaped_w.size());
                g_orig_Text2VShapes(shape, font_file, &shaped_w, fp, scale, was_canceled, ft_fn);
                return;
            }
        }
    }
    g_orig_Text2VShapes(shape, font_file, text_w, fp, scale, was_canceled, ft_fn);
}

void __fastcall Hook_CreateAllCharMesh(void* input, void* result, void* text_cursors, void* shape) {
    struct ScopeFlag {
        bool prev;
        ScopeFlag() : prev(t_in_create_all_char_mesh) { t_in_create_all_char_mesh = true; }
        ~ScopeFlag() { t_in_create_all_char_mesh = prev; }
    } guard;
    g_orig_CreateAllCharMesh(input, result, text_cursors, shape);
}

void* __fastcall Hook_TextDataGetCfg(void* this_obj, void* out_cfg) {
    void* ret = g_orig_TextDataGetCfg(this_obj, out_cfg);
    if (t_in_create_all_char_mesh && g_cfg.enabled && g_cfg.bidi_shaping && ret && g_StdStringAssign) {
        auto* raw = reinterpret_cast<uint8_t*>(ret) + g_text_cfg_text_offset;
        size_t len = *reinterpret_cast<const size_t*>(raw + 0x10);
        size_t cap = *reinterpret_cast<const size_t*>(raw + 0x18);
        if (len > 0 && len < 65536 && cap >= len) {
            const char* data = (cap >= 16) ? *reinterpret_cast<const char* const*>(raw) : reinterpret_cast<const char*>(raw);
            if (data && contains_arabic_utf8(data, data + len)) {
                std::string shaped = shape_and_reorder_text(data, data + len, false);
                if (!shaped.empty()) {
                    g_StdStringAssign(raw, shaped.data(), shaped.size());
                }
            }
        }
    }
    return ret;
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
    g_arabic_active = native_arabic_language(language);
    log_msg("ImGuiWrapper::set_language('%s') -> g_arabic_active=%d", language.c_str(), g_arabic_active ? 1 : 0);
    set_native_arabic_language(g_arabic_active);
    g_orig_SetLanguage(imgui_wrapper, std_string_ptr);
    write_runtime_status(GetModuleHandleW(L"BambuStudio.dll"));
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
    LanguageSupportTargets targets = discover_language_support(m);
    if (!targets.valid()) {
        log_msg("Failed to locate Preferences s_supported_languages or GetLanguageInfo");
        return false;
    }

    log_msg("PreferencesDialog::create_general_tab: 0x%x - 0x%x", targets.pref_fn_begin, targets.pref_fn_end);
    VecInt32* prefs_vec = reinterpret_cast<VecInt32*>(const_cast<uint8_t*>(m.base + targets.prefs_vec_rva));
    if (!prefs_vec->first || prefs_vec->last <= prefs_vec->first) {
        log_msg("Preferences s_supported_languages vector is not initialized yet");
        return false;
    }
    size_t vec_count = static_cast<size_t>(prefs_vec->last - prefs_vec->first);
    log_msg("Found prefs s_supported_languages (%zu entries) at RVA 0x%x", vec_count, targets.prefs_vec_rva);

    g_GetLanguageInfo = reinterpret_cast<GetLanguageInfo_t>(const_cast<uint8_t*>(m.base + targets.get_lang_info_rva));
    log_msg("Found wxLocale::GetLanguageInfo at RVA 0x%x", targets.get_lang_info_rva);

    // wxLANGUAGE_ARABIC == 7; verify via GetLanguageInfo(7)
    constexpr int kWxLanguageArabic = 7;
    void* ar_info = g_GetLanguageInfo(kWxLanguageArabic);
    if (!ar_info || *reinterpret_cast<int*>(ar_info) != kWxLanguageArabic) {
        log_msg("GetLanguageInfo(7) verification failed: %p", ar_info);
        return false;
    }
    // Patch LayoutDirection (+0x70) from wxLayout_RightToLeft (2) -> wxLayout_LeftToRight (1)
    int* layout_dir = reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(ar_info) + 0x70);
    log_msg("wxLANGUAGE_ARABIC LayoutDirection was %d -> setting to 1 (LTR frame, native RTL text)", *layout_dir);
    *layout_dir = 1;

    // Also clear RTL flag on regional Arabic variants (7..30) where WinLang (at +0x38) == 1 (LANG_ARABIC)
    for (int id = 7; id <= 30; ++id) {
        void* info = g_GetLanguageInfo(id);
        if (info && *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x70) == 2) {
            int win_lang = *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x38);
            if (win_lang == 1) {
                *reinterpret_cast<int*>(reinterpret_cast<uint8_t*>(info) + 0x70) = 1;
            }
        }
    }

    // Snapshot original elements before mutating prefs_vec, then find GUI_App's copy in .data
    std::vector<int32_t> snapshot(prefs_vec->first, prefs_vec->last);
    std::vector<VecInt32*> matching_vecs;
    if (m.data.va && m.data.vsize >= sizeof(VecInt32)) {
        for (uint32_t off = 0; off + sizeof(VecInt32) <= m.data.vsize; off += 8) {
            auto* cand = reinterpret_cast<VecInt32*>(const_cast<uint8_t*>(m.base + m.data.va + off));
            if (cand->last > cand->first &&
                static_cast<size_t>(cand->last - cand->first) == snapshot.size() &&
                reinterpret_cast<uintptr_t>(cand->first) > 0x10000 &&
                cand->end >= cand->last) {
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

bool setup_imgui_hooks(const ModuleLayout& m) {
    bool any_hooked = false;
    ImGuiHookTargets t = discover_imgui_hooks(m);
    if (t.wrap_rva) {
        log_msg("ImFont::CalcWordWrapPositionA: 0x%x", t.wrap_rva);
        log_msg("CalcWordWrap callers=%zu unique=%zu -> CalcTextSizeA=0x%x RenderText=0x%x",
                t.wrap_caller_count, t.wrap_unique_fn_count, t.calc_rva, t.render_rva);
    } else {
        log_msg("Warning: CalcWordWrapPositionA mask not found");
    }

    log_msg("ImFontAtlas::AddFontFromFileTTF: 0x%x", t.add_font_rva);

    auto address = [&](uint32_t rva) -> void* { return rva ? const_cast<uint8_t*>(m.base + rva) : nullptr; };
    const HookRequest ui[] = {
        {address(t.add_font_rva), reinterpret_cast<void*>(&Hook_AddFontFromFileTTF), reinterpret_cast<void**>(&g_orig_AddFontFromFileTTF)},
        {address(t.calc_rva), reinterpret_cast<void*>(&Hook_CalcTextSizeA), reinterpret_cast<void**>(&g_orig_CalcTextSizeA)},
        {address(t.render_rva), reinterpret_cast<void*>(&Hook_RenderText), reinterpret_cast<void**>(&g_orig_RenderText)},
    };
    g_capabilities.ui = install_hook_group(ui, std::size(ui));
    any_hooked = g_capabilities.ui;

    TextToolTargets tt = discover_text_tool_hooks(m, t.add_font_rva);
    if (g_capabilities.ui && tt.ready()) {
        const HookRequest text[] = {
            {address(tt.add_font_mem_rva), reinterpret_cast<void*>(&Hook_AddFontFromMemoryTTF), reinterpret_cast<void**>(&g_orig_AddFontFromMemoryTTF)},
            {address(tt.text2vshapes_rva), reinterpret_cast<void*>(&Hook_Text2VShapes), reinterpret_cast<void**>(&g_orig_Text2VShapes)},
            {address(tt.create_all_char_mesh_rva), reinterpret_cast<void*>(&Hook_CreateAllCharMesh), reinterpret_cast<void**>(&g_orig_CreateAllCharMesh)},
            {address(tt.text_get_cfg_rva), reinterpret_cast<void*>(&Hook_TextDataGetCfg), reinterpret_cast<void**>(&g_orig_TextDataGetCfg)},
        };
        g_capabilities.text_tool = install_hook_group(text, std::size(text));
        if (g_capabilities.text_tool) {
            g_text_cfg_text_offset = tt.text_cfg_text_offset;
            g_StdStringAssign = reinterpret_cast<StdStringAssign_t>(address(tt.std_string_assign_rva));
        }
    }
    log_msg("Capability setup: ui=%d text_tool=%d verified_text_offset=0x%x", g_capabilities.ui, g_capabilities.text_tool, tt.text_cfg_text_offset);
    return any_hooked;
}

void setup_language_code_hooks(const ModuleLayout& m) {
    LanguageCodeTargets t = discover_language_code_hooks(m);
    if (t.wx_string_assign_rva && t.current_lang_safe_rva) {
        g_WxStringAssign = reinterpret_cast<WxStringAssign_t>(const_cast<uint8_t*>(m.base + t.wx_string_assign_rva));
        void* target = const_cast<uint8_t*>(m.base + t.current_lang_safe_rva);
        if (MH_CreateHook(target, reinterpret_cast<void*>(&Hook_CurrentLangSafe), reinterpret_cast<void**>(&g_orig_CurrentLangSafe)) == MH_OK) {
            log_msg("Hooked GUI_App::current_language_code_safe at 0x%x", t.current_lang_safe_rva);
        }
    }
    if (t.imgui_set_lang_rva) {
        void* target = const_cast<uint8_t*>(m.base + t.imgui_set_lang_rva);
        if (MH_CreateHook(target, reinterpret_cast<void*>(&Hook_ImGuiSetLanguage), reinterpret_cast<void**>(&g_orig_SetLanguage)) == MH_OK) {
            log_msg("Hooked ImGuiWrapper::set_language at 0x%x", t.imgui_set_lang_rva);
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
    if (!g_cfg.enabled) { write_runtime_status(bambu_dll); return; }

    log_msg("BambuStudio-Arabic runtime hook initializing (base=%p, scale=%.2f, bidi=%d)...",
            bambu_dll, g_cfg.font_scale, g_cfg.bidi_shaping ? 1 : 0);

    ModuleLayout m;
    if (!parse_module(bambu_dll, m)) {
        log_msg("Failed to parse BambuStudio.dll PE headers");
        write_runtime_status(nullptr);
        return;
    }

    if (MH_Initialize() != MH_OK) {
        log_msg("MH_Initialize failed");
        write_runtime_status(bambu_dll);
        return;
    }

    // Read the persisted language before wx creates its cached Label fonts.
    // ImGui language notifications subsequently keep this opt-in synchronized.
    g_arabic_active = native_startup_language(get_appdata_w() + L"\\BambuStudio\\BambuStudio.conf");
    set_native_arabic_language(g_arabic_active);
    if (g_cfg.native_fonts) {
        NativeFontOptions options;
        options.scale = g_cfg.font_scale;
        options.minimum_points = g_cfg.native_min_points;
        options.status_changed = [] { write_runtime_status(GetModuleHandleW(L"BambuStudio.dll")); };
        options.regular_file = utf8_to_wide(find_arabic_font_for("HarmonyOS_Sans_SC_Regular.ttf"));
        options.bold_file = utf8_to_wide(find_arabic_font_for("HarmonyOS_Sans_SC_Bold.ttf"));
        HookRequest requests[3]{};
        if (prepare_native_font_hooks(bambu_dll, options, requests)) {
            g_capabilities.native_fonts = install_hook_group(requests, std::size(requests));
            log_msg("Native fonts: hooks=%d Arabic=%d regular=%s bold=%s min_pt=%.1f scale=%.2f",
                g_capabilities.native_fonts ? 1 : 0, g_arabic_active ? 1 : 0,
                wide_to_utf8(native_regular_family()).c_str(), wide_to_utf8(native_bold_family()).c_str(),
                options.minimum_points, options.scale);
        }
    }

    bool ok_lang = setup_language_support(m);
    bool ok_imgui = setup_imgui_hooks(m);
    setup_language_code_hooks(m);

    if (g_capabilities.rollback_failed || MH_EnableHook(MH_ALL_HOOKS) != MH_OK) {
        log_msg("Hook activation declined; removing disabled/incomplete groups");
        MH_Uninitialize();
        g_capabilities = RuntimeCapabilities{};
        write_runtime_status(bambu_dll);
        return;
    }
    g_capabilities.language = ok_lang;
    g_capabilities.hooks_enabled = true;
    write_runtime_status(bambu_dll);
    log_msg("Hooks installed: lang=%d imgui=%d", ok_lang ? 1 : 0, ok_imgui ? 1 : 0);
}

} // namespace bambu_ar
