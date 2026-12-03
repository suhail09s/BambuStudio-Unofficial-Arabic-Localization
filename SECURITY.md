# Security & Transparency

## How `dbgeng.dll` Works
Bambu Studio (`BambuStudio.dll`) imports `DebugCreate` from `dbgeng.dll` for crash diagnostics. Placing our compiled `dbgeng.dll` beside `bambu-studio.exe` allows extending language support and Dear ImGui Arabic font/shaping at runtime **without modifying `bambu-studio.exe` or `BambuStudio.dll`** (preserving Bambu Lab's official Authenticode signatures).

- **No network access**: `dbgeng.dll` performs zero network I/O.
- **No persistence outside Bambu Studio**: It only loads inside `bambu-studio.exe` and forwards all `dbgeng.dll` calls directly to `%SystemRoot%\System32\dbgeng.dll`.
- **No telemetry or tracking**: Diagnostic logging (`arabic_hook.log`) is disabled by default unless explicitly enabled by the user in Preferences.
- **Reproducible builds**: Releases are built from public source via GitHub Actions (`.github/workflows/release.yml`) with published SHA-256 checksums. You can also build `dbgeng.dll` locally from source by running `runtime_hook\build.bat`.

## Antivirus / SmartScreen Notes
Because `dbgeng.dll` is an unsigned proxy DLL placed next to a signed executable, some antivirus heuristics or Windows SmartScreen may warn on first download. If you prefer not to run prebuilt binaries:
1. Inspect the C++ source in `runtime_hook/src/`.
2. Build `dbgeng.dll` locally with Visual Studio Build Tools (`runtime_hook\build.bat`).

## Reporting Security Issues
If you discover a crash, memory-safety bug, or security concern, please open a GitHub Security Advisory or Issue with steps to reproduce.
