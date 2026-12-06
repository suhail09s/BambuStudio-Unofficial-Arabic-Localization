#include "../src/arabic_shaper.hpp"
#include "../src/hook_discovery.hpp"
#include "../src/hook_group.hpp"

#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

void check_bidi(const char* input, const char* expected_substr, const char* unexpected_substr, const char* name) {
    std::string visual = bambu_ar::shape_and_reorder_for_imgui(input, nullptr);
    if (expected_substr && visual.find(expected_substr) == std::string::npos) {
        std::fprintf(stderr, "FAIL [%s]: expected substring '%s' in visual output '%s' (for input '%s')\n",
                     name, expected_substr, visual.c_str(), input);
        std::exit(1);
    }
    if (unexpected_substr && visual.find(unexpected_substr) != std::string::npos) {
        std::fprintf(stderr, "FAIL [%s]: unexpected substring '%s' found in visual output '%s' (for input '%s')\n",
                     name, unexpected_substr, visual.c_str(), input);
        std::exit(1);
    }
    std::printf("PASS [bidi] %s\n", name);
}

// Builds a minimal 64-bit PE buffer in memory for testing discovery safety.
std::vector<uint8_t> make_synthetic_pe(bool include_pdata, bool include_th_en_xrefs, bool corrupt_chain_unwind) {
    const uint32_t image_size = 0x5000;
    std::vector<uint8_t> img(image_size, 0);

    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(img.data());
    dos->e_magic = IMAGE_DOS_SIGNATURE;
    dos->e_lfanew = 0x80;

    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(img.data() + dos->e_lfanew);
    nt->Signature = IMAGE_NT_SIGNATURE;
    nt->FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
    nt->FileHeader.NumberOfSections = 3;
    nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.SizeOfImage = image_size;
    nt->OptionalHeader.NumberOfRvaAndSizes = IMAGE_NUMBEROF_DIRECTORY_ENTRIES;

    auto* sec = IMAGE_FIRST_SECTION(nt);
    std::memcpy(sec[0].Name, ".text", 5);
    sec[0].VirtualAddress = 0x1000;
    sec[0].Misc.VirtualSize = 0x1000;
    sec[0].Characteristics = IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_EXECUTE;

    std::memcpy(sec[1].Name, ".rdata", 6);
    sec[1].VirtualAddress = 0x2000;
    sec[1].Misc.VirtualSize = 0x1000;
    sec[1].Characteristics = IMAGE_SCN_MEM_READ;

    std::memcpy(sec[2].Name, ".pdata", 6);
    sec[2].VirtualAddress = 0x3000;
    sec[2].Misc.VirtualSize = 0x1000;
    sec[2].Characteristics = IMAGE_SCN_MEM_READ;

    // Place strings in .rdata
    const uint32_t th_rva = 0x2100;
    const uint32_t en_rva = 0x2110;
    std::memcpy(img.data() + th_rva, "th_TH", 6);
    std::memcpy(img.data() + en_rva, "en_US", 6);

    if (include_th_en_xrefs) {
        // LEA RAX, [rip+disp] -> th_TH at 0x1100
        auto write_lea = [&](uint32_t rva, uint32_t target) {
            img[rva + 0] = 0x48;
            img[rva + 1] = 0x8D;
            img[rva + 2] = 0x05;
            int32_t disp = static_cast<int32_t>(target) - static_cast<int32_t>(rva + 7);
            std::memcpy(img.data() + rva + 3, &disp, 4);
        };
        write_lea(0x1100, th_rva);
        write_lea(0x1110, en_rva);
        // CALL rel32 at 0x1117 -> 0x1200
        img[0x1117] = 0xE8;
        int32_t cdisp = static_cast<int32_t>(0x1200) - static_cast<int32_t>(0x1117 + 5);
        std::memcpy(img.data() + 0x1118, &cdisp, 4);
    }

    if (include_pdata) {
        nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION].VirtualAddress = 0x3000;
        nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION].Size = 2 * sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY);

        auto* rf = reinterpret_cast<IMAGE_RUNTIME_FUNCTION_ENTRY*>(img.data() + 0x3000);
        // Intentionally omit 0x1100 from .pdata so get_top_function(0x1100) == nullptr unless chain test
        if (corrupt_chain_unwind) {
            rf[0].BeginAddress = 0x10F0;
            rf[0].EndAddress = 0x1180;
            rf[0].UnwindInfoAddress = 0x4F00; // Unwind flags with CHAININFO pointing near end
            img[0x4F00] = (0x04 << 3) | 1;    // UNW_FLAG_CHAININFO
            img[0x4F02] = 0xFF;               // huge code count pushing chained entry past image_size
        } else {
            // Only cover unrelated RVA range [0x1500..0x1600), leaving th_TH xref 0x1100 uncovered!
            rf[0].BeginAddress = 0x1500;
            rf[0].EndAddress = 0x1600;
            rf[0].UnwindInfoAddress = 0x2200;
            rf[1].BeginAddress = 0x1700;
            rf[1].EndAddress = 0x1800;
            rf[1].UnwindInfoAddress = 0x2208;
        }
    }

    return img;
}

void test_bidi_cases() {
    // 1. Filenames with numeric extension (.3mf)
    check_bidi("تم فتح model.3mf بنجاح", "model.3mf", "3mf.model", "filename_3mf_in_arabic");
    check_bidi("ملف .3mf مدعوم", ".3mf", "3mf.", "leading_dot_3mf");
    check_bidi("حفظ في C:\\Users\\user\\model_v1.2.3mf الآن",
               "C:\\Users\\user\\model_v1.2.3mf", nullptr, "windows_path_3mf");
    check_bidi("المسار /home/user/print-1.3mf جاهز",
               "/home/user/print-1.3mf", nullptr, "unix_path_3mf");

    // 2. Mixed English label + number (PLA 1)
    check_bidi("PLA 1: طباعة", "PLA 1", "1 PLA", "pla_1_leading");
    check_bidi("خيط PLA 1: طباعة", "PLA 1", "1 PLA", "pla_1_inside_arabic");
    check_bidi("المادة PETG 2 جاهزة", "PETG 2", "2 PETG", "petg_2_inside_arabic");

    // 3. Numbers, decimals, signs, units, and brackets inside Arabic
    check_bidi("ارتفاع الطبقة 0.2 مم (100%)", "0.2", "2.0", "decimal_0_2");
    check_bidi("ارتفاع الطبقة 0.2 مم (100%)", "(100%)", ")100%(", "paren_100_percent");
    check_bidi("القيمة -5 مم", "-5", "5-", "negative_minus_5");

    // 4. Plain ASCII passthrough & color markers
    check_bidi("Layer height 0.2 mm", "Layer height 0.2 mm", nullptr, "ascii_passthrough");
    std::string colored = bambu_ar::shape_and_reorder_for_imgui("\x02طباعة\x03 100%", nullptr);
    assert(colored.find("\x02") != std::string::npos && colored.find("\x03") != std::string::npos);
    assert(colored.find("100%") != std::string::npos);
    std::printf("PASS [bidi] color_markers_preserved\n");

    // 5. Brackets around filename inside Arabic
    check_bidi("ملف (model.3mf) جاهز", "(model.3mf)", "3mf.model", "brackets_around_3mf");

    // 6. 3D Text Tool shaping (no color markers): "سهيل" (U+0633 U+0647 U+064A U+0644) -> "ﻞﻴﻬﺳ" (U+FEDE U+FEF4 U+FEEC U+FEB3)
    std::string emb = bambu_ar::shape_and_reorder_text("\xd8\xb3\xd9\x87\xd9\x8a\xd9\x84", nullptr, false);
    if (emb != "\xef\xbb\x9e\xef\xbb\xb4\xef\xbb\xac\xef\xba\xb3") {
        std::fprintf(stderr, "FAIL [emboss] got hex:");
        for (unsigned char c : emb) std::fprintf(stderr, " %02x", c);
        std::fprintf(stderr, "\n");
        std::exit(1);
    }
    std::string emb_multi = bambu_ar::shape_and_reorder_text("أهلا بك", nullptr, false);
    assert(emb_multi.find(" ") != std::string::npos);
    std::printf("PASS [bidi] emboss_3d_text_shaping\n");
}

void test_text_configuration_offset() {
    std::vector<uint8_t> bytes(0x400, 0x90);
    bambu_ar::ModuleLayout m; m.base = bytes.data(); m.image_size = static_cast<uint32_t>(bytes.size()); m.text = {0x100, 0x200};
    const uint8_t call[] = {0xFF,0x50,0x18};
    const uint8_t verified[] = {0xFF,0x50,0x18,0x90,0x48,0x8D,0x90,0x20,0x01,0x00,0x00,
        0x4C,0x8B,0x42,0x10,0x48,0x83,0x7A,0x18,0x10};
    std::memcpy(bytes.data()+0x100, call, sizeof(call));
    std::memcpy(bytes.data()+0x120, call, sizeof(call));
    assert(bambu_ar::discover_text_configuration_offset(m, 0x100, 0x200) == 0);
    std::memcpy(bytes.data()+0x140, verified, sizeof(verified));
    assert(bambu_ar::discover_text_configuration_offset(m, 0x100, 0x200) == 0x120);
    bytes[0x140+19] = 0x20; // No MSVC SSO capacity check: do not accept a bare LEA.
    assert(bambu_ar::discover_text_configuration_offset(m, 0x100, 0x200) == 0);
    bytes[0x140+19] = 0x10;
    std::memcpy(bytes.data()+0x180, verified, sizeof(verified)); bytes[0x180+7] = 0x40;
    assert(bambu_ar::discover_text_configuration_offset(m, 0x100, 0x200) == 0); // Conflicting 0x120 and 0x140.
    assert(bambu_ar::discover_text_configuration_offset(m, 0x100, 0x401) == 0);
    std::printf("PASS [pe] verified_offset_after_multiple_calls_and_ambiguous_decline\n");
}

void test_hook_groups() {
    using namespace bambu_ar;
    TextToolTargets targets{};
    assert(!targets.ready() && targets.text_cfg_text_offset == 0);
    targets.add_font_mem_rva = targets.text2vshapes_rva = targets.create_all_char_mesh_rva = 1;
    targets.text_get_cfg_rva = targets.std_string_assign_rva = 1;
    assert(!targets.ready()); // All addresses alone do not verify a host layout.
    targets.text_cfg_text_offset = 0x123; assert(!targets.ready());
    targets.text_cfg_text_offset = 0x120; assert(targets.ready());
    for (size_t fail = 0; fail < 4; ++fail) {
        void* originals[4]{};
        HookRequest requests[4];
        for (size_t i = 0; i < 4; ++i) requests[i] = {reinterpret_cast<void*>(i + 1), reinterpret_cast<void*>(8), &originals[i]};
        size_t called = 0, removed = 0;
        auto result = create_hook_group(requests, 4, [&](const HookRequest& r) {
            if (called++ == fail) return false;
            *r.original = r.target; return true;
        }, [&](void*) { ++removed; return true; });
        assert(result == HookGroupResult::declined && removed == fail);
        for (auto* original : originals) assert(original == nullptr);
    }
    void* original = nullptr;
    HookRequest r[] = {{reinterpret_cast<void*>(1), reinterpret_cast<void*>(2), &original}, {reinterpret_cast<void*>(3), reinterpret_cast<void*>(2), &original}};
    int count = 0;
    assert(create_hook_group(r, 2, [&](const HookRequest&) { return count++ == 0; }, [](void*) { return false; }) == HookGroupResult::rollback_failed);
    assert(create_hook_group(r, 2, [](const HookRequest&) { return true; }, [](void*) { return true; }) == HookGroupResult::installed);
    std::printf("PASS [hooks] verified_layout_and_atomic_groups\n");
}

void test_hook_discovery_safety() {
    bambu_ar::ModuleLayout m;

    // 1. Null / tiny garbage buffer
    uint8_t tiny[16] = {0};
    assert(!bambu_ar::parse_module_view(nullptr, 0, m));
    assert(!bambu_ar::parse_module_view(tiny, sizeof(tiny), m));
    std::printf("PASS [pe] rejects_null_and_tiny\n");

    // 2. Audit reproduction: synthetic PE containing "th_TH" and "en_US" LEA xrefs,
    //    valid .pdata section, but NO unwind entry matching the "th_TH" caller!
    auto missing_unwind = make_synthetic_pe(true, true, false);
    assert(bambu_ar::parse_module_view(missing_unwind.data(), missing_unwind.size(), m));
    auto lang_code = bambu_ar::discover_language_code_hooks(m);
    assert(lang_code.current_lang_safe_rva == 0);
    assert(lang_code.wx_string_assign_rva == 0);
    assert(lang_code.imgui_set_lang_rva == 0);
    auto lang_sup = bambu_ar::discover_language_support(m);
    assert(!lang_sup.valid());
    auto imgui = bambu_ar::discover_imgui_hooks(m);
    assert(imgui.wrap_rva == 0 && imgui.add_font_rva == 0);
    auto tt = bambu_ar::discover_text_tool_hooks(m, 0);
    assert(tt.add_font_mem_rva == 0 && tt.text2vshapes_rva == 0 && tt.create_all_char_mesh_rva == 0);
    std::printf("PASS [pe] declines_missing_unwind_xref_without_crash\n");

    // 3. Corrupted chained unwind info extending beyond image bounds
    auto corrupt_chain = make_synthetic_pe(true, true, true);
    assert(bambu_ar::parse_module_view(corrupt_chain.data(), corrupt_chain.size(), m));
    auto lc2 = bambu_ar::discover_language_code_hooks(m);
    assert(lc2.current_lang_safe_rva == 0);
    std::printf("PASS [pe] declines_oob_chained_unwind\n");

    // 4. Truncated buffer smaller than declared SizeOfImage
    assert(!bambu_ar::parse_module_view(missing_unwind.data(), 0x200, m));
    std::printf("PASS [pe] rejects_truncated_image\n");
}

} // namespace

int main() {
    test_text_configuration_offset();
    test_hook_groups();
    test_bidi_cases();
    test_hook_discovery_safety();
    std::printf("All C++ runtime tests passed.\n");
    return 0;
}
