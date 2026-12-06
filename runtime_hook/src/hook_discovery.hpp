#pragma once

#include <windows.h>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace bambu_ar {

struct SectionInfo {
    uint32_t va = 0;
    uint32_t vsize = 0;
};

struct ModuleLayout {
    const uint8_t* base = nullptr;
    uint32_t image_size = 0;
    uint64_t image_base = 0;
    SectionInfo text{};
    SectionInfo data{};
    std::vector<SectionInfo> ro_sections;
    const IMAGE_RUNTIME_FUNCTION_ENTRY* pdata = nullptr;
    size_t pdata_count = 0;
};

struct LanguageSupportTargets {
    uint32_t pref_fn_begin = 0;
    uint32_t pref_fn_end = 0;
    uint32_t prefs_vec_rva = 0;
    uint32_t get_lang_info_rva = 0;
    bool valid() const { return pref_fn_begin != 0 && prefs_vec_rva != 0 && get_lang_info_rva != 0; }
};

struct ImGuiHookTargets {
    uint32_t wrap_rva = 0;
    uint32_t calc_rva = 0;
    uint32_t render_rva = 0;
    uint32_t add_font_rva = 0;
    size_t wrap_caller_count = 0;
    size_t wrap_unique_fn_count = 0;
};

struct LanguageCodeTargets {
    uint32_t current_lang_safe_rva = 0;
    uint32_t wx_string_assign_rva = 0;
    uint32_t imgui_set_lang_rva = 0;
};

struct TextToolTargets {
    uint32_t add_font_mem_rva = 0;
    uint32_t text_create_shape_rva = 0;
    uint32_t text_get_cfg_rva = 0;
    uint32_t text2vshapes_rva = 0;
    uint32_t create_all_char_mesh_rva = 0;
    uint32_t std_string_assign_rva = 0;
    uint32_t text_cfg_text_offset = 0; // Zero means unverified; never guess the host ABI.
    bool ready() const {
        return add_font_mem_rva && text2vshapes_rva && create_all_char_mesh_rva &&
            text_get_cfg_rva && std_string_assign_rva && text_cfg_text_offset >= 0x40 &&
            text_cfg_text_offset <= 0x400 && text_cfg_text_offset % alignof(void*) == 0;
    }
};

bool is_rva_range_valid(const ModuleLayout& m, uint32_t rva, size_t len);
bool is_text_rva_valid(const ModuleLayout& m, uint32_t rva, size_t len = 1);
bool is_data_rva_valid(const ModuleLayout& m, uint32_t rva, size_t len = 1);

bool parse_module_view(const uint8_t* base, size_t max_bytes, ModuleLayout& out);
bool parse_module(HMODULE mod, ModuleLayout& out);

uint32_t find_string_rva(const ModuleLayout& m, const char* needle);
std::vector<uint32_t> find_lea_xrefs(const ModuleLayout& m, uint32_t target_rva);
std::vector<uint32_t> find_call_xrefs(const ModuleLayout& m, uint32_t target_rva);

const IMAGE_RUNTIME_FUNCTION_ENTRY* lookup_rf(const ModuleLayout& m, uint32_t rva);
const IMAGE_RUNTIME_FUNCTION_ENTRY* get_top_function(const ModuleLayout& m, uint32_t rva);

LanguageSupportTargets discover_language_support(const ModuleLayout& m);
ImGuiHookTargets discover_imgui_hooks(const ModuleLayout& m);
LanguageCodeTargets discover_language_code_hooks(const ModuleLayout& m);
uint32_t discover_text_configuration_offset(const ModuleLayout& m, uint32_t begin, uint32_t end);
TextToolTargets discover_text_tool_hooks(const ModuleLayout& m, uint32_t add_font_file_rva);

} // namespace bambu_ar
