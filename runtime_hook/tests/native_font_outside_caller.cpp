#include <Windows.h>
namespace { volatile LONG calls = 0; }
extern "C" __declspec(dllexport) HFONT native_font_outside_call(const LOGFONTW* font) {
    HFONT result = CreateFontIndirectW(font);
    InterlockedIncrement(&calls); // Prevent a tail call from masking the caller module.
    return result;
}
