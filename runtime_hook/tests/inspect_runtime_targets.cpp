// Read-only developer compatibility check. Builds an image view from file bytes;
// does not load the DLL, execute its code, or modify an installed application.
#include "../src/hook_discovery.hpp"
#include <fstream>
#include <iterator>
#include <cstring>
#include <cstdio>

int wmain(int argc, wchar_t** argv) {
    if (argc != 2) return 2;
    std::ifstream file(argv[1], std::ios::binary);
    std::vector<uint8_t> disk((std::istreambuf_iterator<char>(file)), {});
    if (disk.size() < sizeof(IMAGE_DOS_HEADER)) return 2;
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(disk.data());
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew < 0 || static_cast<size_t>(dos->e_lfanew) + sizeof(IMAGE_NT_HEADERS64) > disk.size()) return 2;
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(disk.data() + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.SizeOfImage > 1024 * 1024 * 1024) return 2;
    std::vector<uint8_t> image(nt->OptionalHeader.SizeOfImage);
    size_t headers = nt->OptionalHeader.SizeOfHeaders;
    if (headers > disk.size() || headers > image.size()) return 2;
    std::memcpy(image.data(), disk.data(), headers);
    const auto* sections = IMAGE_FIRST_SECTION(nt);
    size_t section_end = reinterpret_cast<const uint8_t*>(sections + nt->FileHeader.NumberOfSections) - disk.data();
    if (section_end > disk.size()) return 2;
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        const auto& s = sections[i];
        if (static_cast<uint64_t>(s.PointerToRawData) + s.SizeOfRawData > disk.size() || static_cast<uint64_t>(s.VirtualAddress) + s.SizeOfRawData > image.size()) return 2;
        std::memcpy(image.data() + s.VirtualAddress, disk.data() + s.PointerToRawData, s.SizeOfRawData);
    }
    bambu_ar::ModuleLayout m;
    if (!bambu_ar::parse_module_view(image.data(), image.size(), m)) return 2;
    auto ui = bambu_ar::discover_imgui_hooks(m);
    auto text = bambu_ar::discover_text_tool_hooks(m, ui.add_font_rva);
    std::printf("ui_font=0x%x calc=0x%x render=0x%x\n", ui.add_font_rva, ui.calc_rva, ui.render_rva);
    std::printf("text_mem=0x%x shape=0x%x mesh=0x%x cfg=0x%x assign=0x%x verified_offset=0x%x ready=%d\n",
        text.add_font_mem_rva, text.text2vshapes_rva, text.create_all_char_mesh_rva, text.text_get_cfg_rva,
        text.std_string_assign_rva, text.text_cfg_text_offset, text.ready());
    return 0;
}
