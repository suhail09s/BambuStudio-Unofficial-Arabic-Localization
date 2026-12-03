#pragma once

#include <Windows.h>

namespace bambu_ar {

// Called once on the main thread right at bambustu_main entry (after static constructors, before wxEntry).
void install_runtime_hooks(HMODULE bambu_dll);

} // namespace bambu_ar
