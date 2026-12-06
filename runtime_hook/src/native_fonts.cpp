#include "native_fonts.hpp"
#include <objidl.h>
#include <gdiplus.h>
#include <intrin.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cwchar>
#include <limits>
#include <vector>

namespace bambu_ar {
namespace {
using namespace Gdiplus;
using namespace Gdiplus::DllExports;
using CreateFontIndirectWFn = HFONT (WINAPI*)(const LOGFONTW*);
using GdipCreateFontFn = GpStatus (WINGDIPAPI*)(const GpFontFamily*, REAL, INT, Unit, GpFont**);
CreateFontIndirectWFn original_gdi = nullptr;
GdipCreateFontFn original_gdip = nullptr;
using ShowWindowFn = BOOL (WINAPI*)(HWND, int);
ShowWindowFn original_show_window = nullptr;
std::atomic<std::uint64_t> dialog_reflows{0};
HMODULE host_module = nullptr;
NativeFontOptions settings;
std::atomic<bool> arabic_active{false};
std::atomic<std::uint64_t> replacements{0};
ULONG_PTR gdip_token = 0;
struct Family { std::wstring name; GpFontFamily* handle = nullptr; };
Family regular_family, bold_family, fallback_family;
thread_local bool inside_font_call = false;
struct Guard { Guard() { inside_font_call = true; } ~Guard() { inside_font_call = false; } };

unsigned current_dpi() {
    using ForWindow = UINT (WINAPI*)(HWND);
    using ForSystem = UINT (WINAPI*)();
    static const auto window_dpi = reinterpret_cast<ForWindow>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
    static const auto system_dpi = reinterpret_cast<ForSystem>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForSystem"));
    if (window_dpi) {
        const HWND window = GetActiveWindow();
        if (window) { const auto dpi = window_dpi(window); if (dpi) return dpi; }
    }
    if (system_dpi) { const auto dpi = system_dpi(); if (dpi) return dpi; }
    HDC dc = GetDC(nullptr);
    const auto dpi = dc ? GetDeviceCaps(dc, LOGPIXELSY) : 96;
    if (dc) ReleaseDC(nullptr, dc);
    return dpi > 0 ? static_cast<unsigned>(dpi) : 96;
}

bool from_host(const void* caller) {
    HMODULE module = nullptr;
    return host_module && GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCWSTR>(caller), &module) && module == host_module;
}

bool arabic_glyphs_available(const wchar_t* name) {
    LOGFONTW lf{}; lf.lfHeight = -20; lf.lfCharSet = DEFAULT_CHARSET;
    if (wcsncpy_s(lf.lfFaceName, name, _TRUNCATE) != 0) return false;
    HFONT font = CreateFontIndirectW(&lf);
    HDC dc = CreateCompatibleDC(nullptr);
    if (!font || !dc) { if (font) DeleteObject(font); if (dc) DeleteDC(dc); return false; }
    const auto previous = SelectObject(dc, font);
    const wchar_t sample[] = {0x0627, 0x0628, 0x0644, 0x0645, 0x064e};
    WORD glyphs[std::size(sample)]{};
    const auto result = GetGlyphIndicesW(dc, sample, static_cast<int>(std::size(sample)), glyphs, GGI_MARK_NONEXISTING_GLYPHS);
    TEXTMETRICW metrics{};
    const bool compact = GetTextMetricsW(dc, &metrics) && metrics.tmHeight <= 28;
    SelectObject(dc, previous); DeleteDC(dc); DeleteObject(font);
    // Very tall Arabic font metrics (e.g. Noto Sans Arabic) overrun Bambu's
    // fixed 28-DIP option rows. Keep that preset for ImGui and use the compact
    // fallback for native controls instead of clipping Arabic descenders.
    return compact && result != GDI_ERROR && std::all_of(std::begin(glyphs), std::end(glyphs), [](WORD glyph) { return glyph != 0xffff && glyph != 0; });
}

Family system_family(const wchar_t* name) {
    Family result;
    if (arabic_glyphs_available(name) && GdipCreateFontFamilyFromName(name, nullptr, &result.handle) == Ok) result.name = name;
    return result;
}

Family file_family(const std::wstring& file) {
    // Native wx/GDI+ controls need installed families. Importing duplicate
    // private copies of Windows fonts caused a GDI+ family-cleanup crash when
    // the Device page loaded. Keep private/custom files on the ImGui path.
    const auto separator = file.find_last_of(L"\\/");
    const auto name = file.substr(separator == std::wstring::npos ? 0 : separator + 1);
    if (_wcsicmp(name.c_str(), L"tahoma.ttf") == 0 || _wcsicmp(name.c_str(), L"tahomabd.ttf") == 0) return system_family(L"Tahoma");
    if (_wcsicmp(name.c_str(), L"segoeui.ttf") == 0 || _wcsicmp(name.c_str(), L"segoeuib.ttf") == 0) return system_family(L"Segoe UI");
    if (_wcsicmp(name.c_str(), L"arial.ttf") == 0 || _wcsicmp(name.c_str(), L"arialbd.ttf") == 0) return system_family(L"Arial");
    return {};
}

void record_replacement() {
    const auto count = replacements.fetch_add(1, std::memory_order_relaxed) + 1;
    // A few text-free capability updates, bounded to eleven writes per process.
    if (settings.status_changed && count <= 1024 && (count & (count - 1)) == 0) settings.status_changed();
}
bool queue_send_layout(HWND window) {
    wchar_t title[128]{};
    RECT client{};
    if (!IsWindowVisible(window) || !GetWindowTextW(window, title, static_cast<int>(std::size(title))) ||
        !is_send_dialog_title(title) || !GetClientRect(window, &client) || client.right <= 0 || client.bottom <= 0 ||
        client.right >= 65536 || client.bottom >= 65536) return false;
    if (!PostMessageW(window, WM_SIZE, SIZE_RESTORED, MAKELPARAM(client.right, client.bottom))) return false;
    // The Send dialog's main scrolled pane has a fixed size. A root-only
    // layout does not resize it, so wx may omit that pane's own size event.
    EnumChildWindows(window, [](HWND child, LPARAM parameter) -> BOOL {
        const HWND parent = reinterpret_cast<HWND>(parameter);
        if (GetParent(child) != parent || !IsWindowVisible(child)) return TRUE;
        wchar_t class_name[64]{}; RECT child_rect{}, parent_rect{};
        if (GetClassNameW(child, class_name, static_cast<int>(std::size(class_name))) && wcsncmp(class_name, L"wx", 2) == 0 &&
            GetClientRect(child, &child_rect) && GetClientRect(parent, &parent_rect) &&
            child_rect.right >= parent_rect.right / 2 && child_rect.bottom >= parent_rect.bottom / 3 &&
            child_rect.right > 0 && child_rect.bottom > 0 && child_rect.right < 65536 && child_rect.bottom < 65536) {
            // wx caches the last client size and ignores a duplicate WM_SIZE.
            // A one-pixel, non-painted round trip invalidates that cache and
            // runs the existing sizer without changing the final geometry.
            RECT bounds{};
            if (GetWindowRect(child, &bounds) && bounds.right - bounds.left > 1) {
                const int width = bounds.right - bounds.left, height = bounds.bottom - bounds.top;
                constexpr UINT flags = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOREDRAW;
                SetWindowPos(child, nullptr, 0, 0, width - 1, height, flags);
                SetWindowPos(child, nullptr, 0, 0, width, height, flags);
                RedrawWindow(child, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
            }
        }
        return TRUE;
    }, reinterpret_cast<LPARAM>(window));
    const auto count = dialog_reflows.fetch_add(1, std::memory_order_relaxed) + 1;
    if (settings.status_changed && count <= 4) settings.status_changed();
    return true;
}

void CALLBACK finish_send_layout(HWND window, UINT, UINT_PTR timer, DWORD) {
    KillTimer(window, timer);
    // Printer selection can reveal the external-spool row asynchronously.
    // One bounded late pass handles that row without polling or changing values.
    if (arabic_active.load(std::memory_order_relaxed)) queue_send_layout(window);
}

BOOL WINAPI hook_show_window(HWND window, int command) {
    const bool eligible_caller = from_host(_ReturnAddress());
    const BOOL was_visible = original_show_window(window, command);
    if (eligible_caller && !was_visible && command != SW_HIDE && arabic_active.load(std::memory_order_relaxed) &&
        IsWindowVisible(window) && (GetWindowLongPtrW(window, GWL_STYLE) & WS_CHILD)) {
        wchar_t title[64]{};
        GetWindowTextW(window, title, static_cast<int>(std::size(title)));
        // The printer status timer reveals this row after the dialog's first
        // layout, without calling Layout(). Reflow after the exact row appears.
        if (wcscmp(title, L"\u0623\u0644\u0648\u0627\u0646 \u062e\u0627\u0631\u062c\u064a\u0629") == 0) {
            const HWND root = GetAncestor(window, GA_ROOT);
            wchar_t root_title[128]{};
            if (root && GetWindowTextW(root, root_title, static_cast<int>(std::size(root_title))) && is_send_dialog_title(root_title))
                SetTimer(root, reinterpret_cast<UINT_PTR>(&finish_send_layout), 50, &finish_send_layout);
        }
    }
    if (eligible_caller && !was_visible && command != SW_HIDE && arabic_active.load(std::memory_order_relaxed) &&
        IsWindowVisible(window) && !(GetWindowLongPtrW(window, GWL_STYLE) & WS_CHILD)) {
        if (queue_send_layout(window)) {
            SetTimer(window, reinterpret_cast<UINT_PTR>(&finish_send_layout), 350, &finish_send_layout);
        }
    }
    return was_visible;
}
HFONT WINAPI hook_gdi(const LOGFONTW* input) {
    if (!input || inside_font_call || !arabic_active.load(std::memory_order_relaxed) || !from_host(_ReturnAddress()) ||
        !is_native_ui_family(input->lfFaceName) || input->lfCharSet == SYMBOL_CHARSET || input->lfHeight == 0) return original_gdi(input);
    Guard guard;
    LOGFONTW adjusted = *input;
    const auto& family = input->lfWeight >= FW_SEMIBOLD ? bold_family : regular_family;
    const auto size = native_font_size(static_cast<float>(std::abs(static_cast<long long>(input->lfHeight))), settings.scale, settings.minimum_points, current_dpi(), true);
    if (size <= 0 || size > 32767) return original_gdi(input);
    adjusted.lfHeight = static_cast<LONG>(std::lround(size)) * (input->lfHeight < 0 ? -1 : 1);
    adjusted.lfWidth = 0; // Let the selected font supply its natural glyph widths.
    adjusted.lfCharSet = DEFAULT_CHARSET;
    wcsncpy_s(adjusted.lfFaceName, family.name.c_str(), _TRUNCATE);
    HFONT result = original_gdi(&adjusted);
    if (result) { record_replacement(); return result; }
    return original_gdi(input);
}

GpStatus WINGDIPAPI hook_gdip(const GpFontFamily* family, REAL size, INT style, Unit unit, GpFont** output) {
    if (!family || !output || inside_font_call || !arabic_active.load(std::memory_order_relaxed) || !from_host(_ReturnAddress()) ||
        (unit != UnitPixel && unit != UnitPoint)) return original_gdip(family, size, style, unit, output);
    wchar_t name[LF_FACESIZE]{};
    if (GdipGetFamilyName(family, name, 0x409) != Ok || !is_native_ui_family(name)) return original_gdip(family, size, style, unit, output);
    Guard guard;
    const auto adjusted = native_font_size(size, settings.scale, settings.minimum_points, current_dpi(), unit == UnitPixel);
    if (adjusted <= 0) return original_gdip(family, size, style, unit, output);
    const auto& selected = (style & FontStyleBold) ? bold_family : regular_family;
    auto status = original_gdip(selected.handle, adjusted, style, unit, output);
    if (status != Ok) status = original_gdip(fallback_family.handle, adjusted, style, unit, output);
    if (status == Ok) { record_replacement(); return status; }
    return original_gdip(family, size, style, unit, output);
}
}

bool is_send_dialog_title(const wchar_t* title) {
    return title && (_wcsicmp(title, L"Send print job") == 0 ||
        wcscmp(title, L"\u0625\u0631\u0633\u0627\u0644 \u0645\u0647\u0645\u0629 \u0627\u0644\u0637\u0628\u0627\u0639\u0629") == 0);
}
bool is_native_ui_family(const wchar_t* family) {
    return family && _wcsicmp(family, L"HarmonyOS Sans SC") == 0;
}

float native_font_size(float requested, float scale, float minimum_points, unsigned dpi, bool pixels) {
    if (!std::isfinite(requested) || requested <= 0 || requested > 32767 || !std::isfinite(scale) ||
        scale < 0.65f || scale > 1.80f || !std::isfinite(minimum_points) || minimum_points < 9 || minimum_points > 18 || dpi < 48 || dpi > 768) return 0;
    const float minimum = pixels ? minimum_points * static_cast<float>(dpi) / 72.0f : minimum_points;
    return std::max(requested * scale, minimum);
}

bool native_arabic_language(const std::string& language) {
    return language == "ar" || language.rfind("ar_", 0) == 0 || language.rfind("ar-", 0) == 0;
}

bool native_arabic_startup_config(const std::string& json) {
    // Match the same persisted language field used by the installer. Bound input
    // and skip quoted strings so text inside an unrelated string cannot opt in.
    for (size_t pos = 0; pos < json.size();) {
        if (json[pos++] != '"') continue;
        std::string token;
        bool escaped = false, closed = false;
        while (pos < json.size()) {
            char ch = json[pos++];
            if (escaped) { token += '?'; escaped = false; continue; }
            if (ch == '\\') { escaped = true; continue; }
            if (ch == '"') { closed = true; break; }
            token += ch;
        }
        if (!closed) return false;
        if (token != "language") continue;
        auto skip_space = [&]() { while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\r' || json[pos] == '\n' || json[pos] == '\t')) ++pos; };
        skip_space(); if (pos == json.size() || json[pos++] != ':') continue;
        skip_space(); if (pos == json.size() || json[pos++] != '"') return false;
        const auto end = json.find('"', pos);
        return end != std::string::npos && native_arabic_language(json.substr(pos, end - pos));
    }
    return false;
}

bool native_startup_language(const std::wstring& config_path) {
    FILE* file = nullptr;
    if (_wfopen_s(&file, config_path.c_str(), L"rb") != 0 || !file) return false;
    std::string bytes; char buffer[4096]; size_t read = 0;
    while ((read = std::fread(buffer, 1, sizeof(buffer), file)) != 0 && bytes.size() + read <= 16 * 1024 * 1024) bytes.append(buffer, read);
    const bool valid = !std::ferror(file) && std::feof(file);
    std::fclose(file);
    return valid && native_arabic_startup_config(bytes);
}

bool prepare_native_font_hooks(HMODULE host, const NativeFontOptions& options, HookRequest (&requests)[3]) {
    if (!host || gdip_token || !native_font_size(12, options.scale, options.minimum_points, 96, false)) return false;
    GdiplusStartupInput startup;
    if (GdiplusStartup(&gdip_token, &startup, nullptr) != Ok) return false;
    fallback_family = system_family(L"Segoe UI");
    if (!fallback_family.handle) fallback_family = system_family(L"Tahoma");
    if (!fallback_family.handle) return false;
    regular_family = file_family(options.regular_file);
    bold_family = file_family(options.bold_file);
    if (!regular_family.handle) regular_family = fallback_family;
    if (!bold_family.handle) bold_family = regular_family;
    auto* gdi = GetProcAddress(GetModuleHandleW(L"gdi32.dll"), "CreateFontIndirectW");
    auto* gdip = GetProcAddress(GetModuleHandleW(L"gdiplus.dll"), "GdipCreateFont");
    auto* show = GetProcAddress(GetModuleHandleW(L"user32.dll"), "ShowWindow");
    if (!gdi || !gdip || !show) return false;
    settings = options; host_module = host;
    requests[0] = {reinterpret_cast<void*>(gdi), reinterpret_cast<void*>(&hook_gdi), reinterpret_cast<void**>(&original_gdi)};
    requests[1] = {reinterpret_cast<void*>(gdip), reinterpret_cast<void*>(&hook_gdip), reinterpret_cast<void**>(&original_gdip)};
    requests[2] = {reinterpret_cast<void*>(show), reinterpret_cast<void*>(&hook_show_window), reinterpret_cast<void**>(&original_show_window)};
    return true;
}

void set_native_arabic_language(bool active) { arabic_active.store(active, std::memory_order_relaxed); }
bool native_fonts_requested() { return arabic_active.load(std::memory_order_relaxed); }
std::uint64_t native_font_replacements() { return replacements.load(std::memory_order_relaxed); }
std::uint64_t native_dialog_reflows() { return dialog_reflows.load(std::memory_order_relaxed); }
std::wstring native_regular_family() { return regular_family.name; }
std::wstring native_bold_family() { return bold_family.name; }
}
