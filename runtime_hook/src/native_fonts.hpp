#pragma once
#include <Windows.h>
#include "hook_group.hpp"
#include <cstdint>
#include <string>

namespace bambu_ar {
struct NativeFontOptions {
    float scale = 1.10f;
    float minimum_points = 12.0f;
    std::wstring regular_file;
    std::wstring bold_file;
    void (*status_changed)() = nullptr;
};

// The host's Label fonts are the only source family eligible for replacement.
bool is_native_ui_family(const wchar_t* family);
float native_font_size(float requested, float scale, float minimum_points, unsigned dpi, bool pixels);
bool native_arabic_language(const std::string& language);
bool native_arabic_startup_config(const std::string& json);
bool native_startup_language(const std::wstring& config_path);

// Called before wxEntry, outside DllMain. The three requests must be installed as
// one disabled hook group and enabled together by the existing runtime engine.
bool prepare_native_font_hooks(HMODULE host, const NativeFontOptions& options, HookRequest (&requests)[3]);
void set_native_arabic_language(bool active);
bool native_fonts_requested();
std::uint64_t native_font_replacements();
std::uint64_t native_dialog_reflows();
bool is_send_dialog_title(const wchar_t* title);
std::wstring native_regular_family();
std::wstring native_bold_family();
}
