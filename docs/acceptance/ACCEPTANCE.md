# Arabic 3D Text acceptance project

Open `Arabic-3D-Text-Acceptance.3mf` **as a project** in Bambu Studio. It contains
a base and eight named text parts with native `text_info` metadata, logical Arabic
strings, and independently shaped reference meshes. It uses Segoe UI on Windows;
no font binary, DLL, printer account, or machine-specific profile is embedded.
Choose your printer profile if prompted. This is a test fixture, not tuned print settings.

## Record before testing

- Bambu version, Windows version, add-on DLL SHA-256, and font.
- Full/Safe Mode and the report from **Preview & diagnostics → Copy diagnostics**.
- Save your working copy under a new name. Keep this original as the reference.

## Manual gates — no automated claim of a live pass

1. Confirm all eight reference meshes load and match the case names in `cases.json`.
2. Select each text part and open the **3D Text Tool**. Confirm the input contains its
   original logical text, including marks and newlines (not reversed presentation forms).
3. Insert and delete letters at the start, middle, and end. Move the cursor and select
   text across joined letters and lam–alef. Exercise undo/redo and paste mixed labels.
4. Regenerate each text mesh. Compare joining, marks, numbers, units, brackets and
   line layout with the original reference. Missing diacritics are a **recorded failure**,
   not a reason to silently delete them from the test or mark it passed.
5. Change fonts between Segoe UI, Tahoma and Noto Sans Arabic, then change text size,
   thickness, spacing and alignment. Check for missing glyphs, clipping and crashes.
6. Save `.3mf`, close Bambu Studio, reopen it, and repeat an edit. Confirm logical
   text, style, mesh orientation and placement survived. Export STL; reimport it and
   compare geometry. STL is flattened geometry and is not expected to retain editable text.
7. In a separate clean Bambu Studio installation without the add-on, open the saved
   `.3mf` and STL. Stored meshes should remain visible. Arabic **regeneration** without
   the add-on is not expected to acquire the add-on's shaping support.
8. Test Safe Mode separately: menus may be Arabic, but 3D text shaping is unavailable.
   Diagnostics must not claim the Full Mode hooks are active.

## Results template

| Case | Input/cursor | Regenerated mesh | Undo/redo | Save/reopen | STL | Font | Notes |
|---|---|---|---|---|---|---|---|
| joining | pending | pending | pending | pending | pending | | |
| lam-alef | pending | pending | pending | pending | pending | | |
| diacritics | pending | pending | pending | pending | pending | | |
| mixed-label | pending | pending | pending | pending | pending | | |
| multiline | pending | pending | pending | pending | pending | | |
| filename | pending | pending | pending | pending | pending | | |
| numbers | pending | pending | pending | pending | pending | | |
| brackets | pending | pending | pending | pending | pending | | |

Automatic verification checks the ZIP/XML, logical metadata and closed, consistently
oriented positive-volume meshes. It does **not** certify Bambu's live editing/export path.
The source schema is pinned in `.github/upstream-revision.json`.

Developer regeneration: `python tools/generate_acceptance_project.py` on Windows,
with `fonttools`, `shapely`, `trimesh`, `numpy`, `mapbox-earcut`, `uharfbuzz` and
`python-bidi` installed. These packages are not required by the installer or test fixture.
