#include "bambu_hook.hpp"

#include <Windows.h>
#include <cstdint>
#include <cstring>

namespace {

HMODULE g_real_dbgeng = nullptr;
HMODULE g_bambu_dll = nullptr;

void ensure_real_dbgeng() {
    if (g_real_dbgeng) return;
    wchar_t sys_dir[MAX_PATH] = {};
    UINT len = GetSystemDirectoryW(sys_dir, MAX_PATH);
    if (len > 0 && len + 16 < MAX_PATH) {
        wcscat_s(sys_dir, L"\\dbgeng.dll");
        g_real_dbgeng = LoadLibraryW(sys_dir);
    }
}

FARPROC get_real_proc(const char* name) {
    ensure_real_dbgeng();
    return g_real_dbgeng ? GetProcAddress(g_real_dbgeng, name) : nullptr;
}

// One-shot trampoline on BambuStudio.dll!bambustu_main
using BambuMain_t = int(__cdecl*)(int argc, wchar_t** argv);
uint8_t* g_bambu_main_addr = nullptr;
uint8_t g_saved_bytes[14] = {};
bool g_initialized = false;

void restore_bambu_main() {
    if (!g_bambu_main_addr) return;
    DWORD old_prot = 0;
    if (VirtualProtect(g_bambu_main_addr, sizeof(g_saved_bytes), PAGE_EXECUTE_READWRITE, &old_prot)) {
        std::memcpy(g_bambu_main_addr, g_saved_bytes, sizeof(g_saved_bytes));
        VirtualProtect(g_bambu_main_addr, sizeof(g_saved_bytes), old_prot, &old_prot);
        FlushInstructionCache(GetCurrentProcess(), g_bambu_main_addr, sizeof(g_saved_bytes));
    }
}

int __cdecl Hooked_bambustu_main(int argc, wchar_t** argv) {
    restore_bambu_main();
    if (!g_initialized) {
        g_initialized = true;
        bambu_ar::install_runtime_hooks(g_bambu_dll);
    }
    auto orig = reinterpret_cast<BambuMain_t>(g_bambu_main_addr);
    return orig(argc, argv);
}

void install_entry_trampoline(HMODULE bambu_dll) {
    FARPROC proc = GetProcAddress(bambu_dll, "bambustu_main");
    if (!proc) return;
    g_bambu_dll = bambu_dll;
    g_bambu_main_addr = reinterpret_cast<uint8_t*>(proc);

    DWORD old_prot = 0;
    if (!VirtualProtect(g_bambu_main_addr, sizeof(g_saved_bytes), PAGE_EXECUTE_READWRITE, &old_prot)) {
        return;
    }
    std::memcpy(g_saved_bytes, g_bambu_main_addr, sizeof(g_saved_bytes));

    uint8_t jmp[14] = {0xFF, 0x25, 0x00, 0x00, 0x00, 0x00};
    uintptr_t dst = reinterpret_cast<uintptr_t>(&Hooked_bambustu_main);
    std::memcpy(jmp + 6, &dst, 8);
    std::memcpy(g_bambu_main_addr, jmp, sizeof(jmp));

    VirtualProtect(g_bambu_main_addr, sizeof(g_saved_bytes), old_prot, &old_prot);
    FlushInstructionCache(GetCurrentProcess(), g_bambu_main_addr, sizeof(g_saved_bytes));
}

} // namespace

extern "C" {

HRESULT STDAPICALLTYPE Proxy_DebugCreate(REFIID InterfaceId, PVOID* Interface) {
    using Fn = HRESULT(STDAPICALLTYPE*)(REFIID, PVOID*);
    static Fn fn = reinterpret_cast<Fn>(get_real_proc("DebugCreate"));
    return fn ? fn(InterfaceId, Interface) : E_FAIL;
}

HRESULT STDAPICALLTYPE Proxy_DebugCreateEx(REFIID InterfaceId, DWORD DbgEngOptions, PVOID* Interface) {
    using Fn = HRESULT(STDAPICALLTYPE*)(REFIID, DWORD, PVOID*);
    static Fn fn = reinterpret_cast<Fn>(get_real_proc("DebugCreateEx"));
    return fn ? fn(InterfaceId, DbgEngOptions, Interface) : E_FAIL;
}

HRESULT STDAPICALLTYPE Proxy_DebugConnect(PCSTR RemoteOptions, REFIID InterfaceId, PVOID* Interface) {
    using Fn = HRESULT(STDAPICALLTYPE*)(PCSTR, REFIID, PVOID*);
    static Fn fn = reinterpret_cast<Fn>(get_real_proc("DebugConnect"));
    return fn ? fn(RemoteOptions, InterfaceId, Interface) : E_FAIL;
}

HRESULT STDAPICALLTYPE Proxy_DebugConnectWide(PCWSTR RemoteOptions, REFIID InterfaceId, PVOID* Interface) {
    using Fn = HRESULT(STDAPICALLTYPE*)(PCWSTR, REFIID, PVOID*);
    static Fn fn = reinterpret_cast<Fn>(get_real_proc("DebugConnectWide"));
    return fn ? fn(RemoteOptions, InterfaceId, Interface) : E_FAIL;
}

} // extern "C"

BOOL APIENTRY DllMain(HMODULE hModule, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hModule);
        HMODULE bambu = GetModuleHandleW(L"BambuStudio.dll");
        if (bambu) {
            install_entry_trampoline(bambu);
        }
    } else if (reason == DLL_PROCESS_DETACH) {
        if (g_real_dbgeng) {
            FreeLibrary(g_real_dbgeng);
            g_real_dbgeng = nullptr;
        }
    }
    return TRUE;
}
