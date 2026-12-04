#pragma once

#include <string>

namespace bambu_ar {

// Fast check for any UTF-8 Arabic script bytes (U+0600..U+06FF, U+0750..U+077F, U+08A0..U+08FF).
bool contains_arabic_utf8(const char* begin, const char* end);

// Shapes Arabic letters into Unicode Presentation Forms-B (with Lam-Alef ligatures)
// and performs UAX#9-style BiDi visual reordering per line for Dear ImGui.
// Preserves ImGui 0x01/0x02/0x03 color markers and optional "##" ID suffixes.
std::string shape_and_reorder_for_imgui(const char* begin, const char* end);

// General-purpose shaping & BiDi reordering helper; set allow_color_markers=false
// for 3D embossed text or plain multiline text where 0x01/0x02/0x03 are not UI control bytes.
std::string shape_and_reorder_text(const char* begin, const char* end, bool allow_color_markers);

} // namespace bambu_ar
