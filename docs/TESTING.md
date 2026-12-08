# Local testing and recovery

This revision is intentionally uncommitted and has not been published. The latest
previously recorded tested **Bambu Studio** version is in `compatibility.json`.
That application version is separate from whether this new add-on build has passed
your manual acceptance tests. Version detection never changes the tested list.

## Automated checks (Windows / developer checkout)

```powershell
runtime_hook\build.bat
python tools\sync_recovery_core.py --check
python tools\update_compatibility_docs.py --check
python tools\mo_compiler.py compile translations\BambuStudio_ar.po translations\BambuStudio.mo
python tools\package_release.py
python tests\verify_po_and_packaging.py
python tools\build_full_mode_catalog.py --check
python tests\test_full_mode_catalog.py
python tools\update_safe_mode_fallbacks.py --check
python tests\test_safe_mode_catalog.py
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_safe_mode_installer.ps1
powershell -STA -NoProfile -ExecutionPolicy Bypass -File tests\test_installer_progress.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_installer_fixtures.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_recovery_failures.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_packaged_installer.ps1
python tests\verify_acceptance_project.py
```

CI checks out the exact Bambu source revision in `.github/upstream-revision.json`.
Patch application is mandatory in CI; a developer without that checkout gets an
explicit skip for application, not a fabricated pass. Full upstream application
compilation is not part of this small add-on's workflow.

For an offscreen UI rendering check (no install/uninstall action is clicked):

```powershell
powershell -STA -NoProfile -ExecutionPolicy Bypass -File tests\render_installer_preview.ps1 -OutputDir C:\Temp\BambuArabicUiCheck
```

## Safe Mode and installer checks

The Preview & Diagnostics tab is hidden. Use **Save diagnostic log** to export an
existing `%APPDATA%\BambuStudio\arabic_hook.log`; saving a copy never enables logging
or changes the original. For a new log, enable logging in Full Mode, save preferences,
restart Bambu Studio and reproduce the issue. Verify Cancel saves nothing and that
an absent log produces a useful message. Safe Mode does not generate the DLL log.

- Close Bambu Studio, extract the complete ZIP, and double-click `Install-Arabic.bat`.
  Confirm the GUI opens without a lingering PowerShell console. Install in Safe Mode: observe the in-form
  stage/status changes, then restart Bambu Studio in the Turkish language slot.
- Hover Add plate, Move, Rotate, Scale, Cut and Text. Slice a model and inspect
  progress and Daily Tips. These unsupported ImGui surfaces should use English;
  native menus and supported web pages retain Arabic. Shared gettext keys can
  also fall back to English in native controls. User text is not translated.
- Cancel a required UAC prompt: the installer should report cancellation and
  unlock its controls. It must never show success on a failed worker exit.
  Retry and verify the install succeeds. Closing/repeated actions are blocked
  during installation; the worker's error details appear in the form's dialog.
- The automated progress fixture uses the real hidden child process against
  mock folders. Its launch shim omits UAC so CI can run it; the actual Windows
  approval dialog and installed application's appearance remain manual checks.
- In a sparse upstream checkout, add `--supplement-root <folder>` to the coverage
  updater; that folder must contain the four pinned `src/libslic3r` progress files.

## Full Mode native font fix

`AMSSetting.cpp` and `SelectMachine.cpp` use native Label fonts outside the old
ImGui font merge. Full Mode now installs an atomic group for GDI/GDI+ fonts and Send dialog layout:
`CreateFontIndirectW`, `GdipCreateFont`, and `ShowWindow`. Only calls from BambuStudio.dll requesting
the stock HarmonyOS Sans SC label family in an Arabic language session qualify.
The chosen Arabic-capable compact font and shared scale apply to measurement and
drawing. Minimum native size is 12 points, converted for the current window DPI.
Already-adjusted, icon, symbol, unrelated and non-Arabic font requests are excluded.
The Send dialog receives a layout request at its first visible show and one bounded 350 ms follow-up. Revealing the exact external-spool caption schedules another single 50 ms refresh. A same-size `WM_SIZE` alone proved insufficient in the real application: wx caches the size. The main pane therefore makes a non-painted one-pixel size round trip to run its existing sizer, restoring the original geometry before painting. This does not select printers, toggle options or submit jobs. Other dialogs and non-Arabic sessions are excluded. A numeric `native_dialog_reflows` count is included in the local capability report.

The native path uses installed Tahoma, Segoe UI, or Arial for those presets.
Noto Sans Arabic and custom files fall back to Segoe UI/Tahoma so Bambu's 28-DIP
rows remain usable. Native code never imports private GDI+ font copies: live
Device-page testing exposed a family-cleanup crash with those copies, including
when their collections were retained. This does not change the ImGui preset.
`native_fonts=0` can disable native overrides independently;
`native_min_points` accepts 9–18, default 12. The installer preserves both settings.
Restart Bambu Studio to rebuild its cached native fonts after any font change.

`runtime_hook/build.bat` compiles and runs `tests/run_native_fonts.ps1`. Tests use
real Windows GDI/GDI+ calls in an isolated host and verify both APIs, pixel/point
units, 75–160% scaling, 96–288 DPI policy, regular/bold styling, module and language
isolation, atomic rollback, idempotence, and 1,000 requests without GDI handle leaks.
They render representative Arabic AMS/Send labels using the original Bambu font
and the replacement. These images are rendering fixtures, not screenshots of the
actual AMS/Send dialogs. The GDI+ test also obtains, measures and releases the
created font's family, matching the wx measurement lifecycle. Test fixtures that
load Bambu's source font clone borrowed families before owning/deleting them;
the shipped native font override uses installed system families exclusively.

Implementation references: [wx native font creation](https://github.com/wxWidgets/wxWidgets/blob/v3.2.6/src/msw/font.cpp),
[wx GDI+ font creation](https://github.com/wxWidgets/wxWidgets/blob/v3.2.6/src/msw/graphics.cpp),
and the Windows SDK `GdiplusFontCollection.h` ownership rules.

The Full Mode catalog is generated as `translations/BambuStudio_full.mo` from the unchanged base catalog plus `full_mode_compact_labels.json`. Only two fixed-row captions are shortened; their descriptive tooltips are preserved. Native tests measure their actual GDI widths against 150-DIP and 110-DIP budgets across the preset matrix. Rebuild it after editing the base PO/MO with `python tools/build_full_mode_catalog.py`; packaging rebuilds it automatically.

Manual acceptance: launch Full Mode in Arabic at 100%, 125%, and 150% display
scaling. Inspect AMS settings, send/print options and their red warnings, tooltips,
bold headings, native edit controls, and long wrapped explanations. Check for
clipping/overlap before and after increasing the add-on scale. Verify English and
Safe Mode remain unchanged. Automated font tests do not certify every Bambu layout.

## Recovery semantics

`Recovery-Core.ps1` is shared by the installer. Its generated embedded copy keeps
`Uninstall-Arabic.ps1` usable without sibling scripts. After changing the engine,
run `python tools/sync_recovery_core.py`; CI rejects divergent copies.

- A process-wide file lock prevents simultaneous operations in one installation.
- `.arabic-transaction.json` and `.arabic-recovery-<id>` hold write-ahead intent and
  hashed originals. Snapshot directories have a protected ACL limited to the current
  user, SYSTEM and Administrators. Same-directory atomic replacements avoid partially written files.
- A normal failure restores the pre-operation state. After interruption, the next
  install/uninstall recovers the journal first. An external edit or damaged snapshot
  stops recovery and preserves the journal for review rather than overwriting data.
- `arabic_manifest.json` tracks installed files and the original backups. Uninstall
  removes only matching owned files and restores only backups with matching hashes.
  It restores a missing target when its original backup and version are valid.
- If an app update, user edit, damaged backup or file lock prevents safe cleanup,
  recovery records remain. Read the diagnostic report; preserve all recovery files
  before manually resolving the conflict. Never delete uncertain backups as a shortcut.
- Pre-existing Arabic catalogs, fonts and defaults are backed up before replacement;
  unrelated sibling files are never removed recursively.

## Runtime capability checks

UI shaping and 3D text hooks are registered in complete groups; partial creation is
rolled back. A text configuration offset is required and must be corroborated by the
returned string's size/capacity accesses. Missing or ambiguous layouts decline.
The minimal `%APPDATA%\BambuStudio\arabic_runtime_status.ini` report is separate
from detailed logging. The installer accepts it as current only when PID, selected
installation, PE module identity and report time match a running Bambu Studio process.

The developer `runtime_hook/tests/inspect_runtime_targets.cpp` can inspect an installed
DLL **without loading or executing it**. On the available `02.09.02.63` DLL (SHA-256
`9f859ff6c85730f684ef899aa532d1a4674b0f1f0fe9be0be0742d6ab31e82b3`), the readonly
inspector recognizes the text group and derives offset `0x120`. A bounded assembly
inspection found the relevant string access after the third configuration call;
earlier calls do not access text. Regression tests cover that pattern and reject
conflicting layouts. This is static compatibility evidence, not a live UI pass.
An attempted REA/Ghidra decompilation timed out; it supplies no decompiled/runtime evidence.

## Manual release gate

### Local Computer Use check, 2026-12-06

Tested the installed Windows Bambu Studio **02.09.02.63**, Full Mode in Arabic,
with **Tahoma at 110%** and the default **12-point native minimum**, using the
actual project-folder installer and DLL. The final native DLL SHA-256 is
`a5bd5ac53f6af5be9806ff6797374e95f1bc59f422ef6915a4c4964e7bce87f9`.
Device status and the AMS settings dialog loaded with native fonts enabled;
AMS headings and explanations were readable and wrapped inside the dialog.
No checkbox, reset, calibration, load/unload, movement or print command was used.

The initial candidate passed offscreen tests but crashed when the Device page
loaded. Local crash dumps placed the failure in GDI+ font-family deletion.
Disabling native hooks avoided it; retaining private collections did not.
The final implementation uses installed font families and passed the same live
Device/AMS sequence. Keep this regression check in future manual testing.

The Send setup dialog was checked on its first opening after a clean restart.
The short bed-leveling caption and Auto/On/Off buttons fit. The external-spool
row appeared below the filament panel, without manually reselecting a printer.
The local model was sliced; the final Send action was never clicked.

The capture tool displayed the OpenGL model viewport as blank while model
thumbnails and slicing remained available. This session does **not** certify
viewport rendering, 3D Arabic text editing/export, all display scales, every
dialog, or the Windows UAC interaction. The installer has separate automated
rendering/progress/recovery/package checks. Finish the acceptance checklist
below before publishing. Changes remain local and uncommitted.

Open [the acceptance project](acceptance/Arabic-3D-Text-Acceptance.3mf) and complete
[the eight-case checklist](acceptance/ACCEPTANCE.md). Include a second clean Bambu
installation for viewing saved meshes without the add-on. Do not infer live editing,
cursor, undo, font or export correctness from the automated string tests alone.
The diacritics case is deliberately retained: the existing shaper drops marks in
some paths, so mark placement is a known acceptance concern, not an automated pass.

After completing real compatibility tests, update `compatibility.json` deliberately,
run `python tools/update_compatibility_docs.py`, and record your evidence before publishing.
