#!/usr/bin/env python3
"""
CI verification gate for BambuStudio-Arabic:
1. PO/MO integrity, zero untranslated prose, and 6-form Arabic plural coverage.
2. Upstream patch header sanity (and git apply --check when upstream_BambuStudio is present).
3. Complete license bundles across all 3 release ZIP archives.
"""

from __future__ import annotations

import gettext
import json
import os
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import mo_compiler  # noqa: E402

INTENTIONALLY_ENGLISH = {
    "°", "100%", "%", "°C", "accel_to_decel", "TPU285",
    "counter_limit_min", "counter_limit_max", "hole_limit_min", "hole_limit_max",
    "diameter_limit", "Arachne", " ", "(LAN)", "Wiki", "%d ℃", "AMS", "%s %s:",
    "Ctrl+", "V", "*", "3DBenchy", "ksr FDMTest", "SVG", "Bambu Lab %s", "Esc",
    "Shift + Enter", "Shift + L", "^", "Helio Additive", "HELIO ADDITIVE",
    "Shift+A", "Shift+R", "Shift+Tab", "Shift+E", "Shift+D", "VFA",
    "100 %", "%d%%", "%d", "\n", "(%d)", "0", "%s: %s", '"%1%"', "%1%", "/", "TPU", "...",
}


def check_po_and_mo() -> None:
    po_path = os.path.join(ROOT, "translations", "BambuStudio_ar.po")
    mo_path = os.path.join(ROOT, "translations", "BambuStudio.mo")

    entries = mo_compiler.parse_po(po_path)
    non_header = [e for e in entries if not e.is_header]
    assert len(non_header) == 6516, f"Expected 6516 strings, found {len(non_header)}"

    kept_en = []
    untranslated = []
    plurals = []

    for e in non_header:
        assert not e.is_fuzzy, f"Fuzzy entry left in PO: {e.msgid!r}"
        if e.msgid_plural is not None:
            plurals.append(e)
            assert set(e.msgstr_plural.keys()) == {0, 1, 2, 3, 4, 5}, (
                f"Plural entry missing 6 Arabic forms: {e.msgid!r} -> {sorted(e.msgstr_plural.keys())}"
            )
            assert e.msgstr_plural[2] != e.msgstr_plural[3], (
                f"Dual [2] and 3..10 [3] identical for {e.msgid!r}: {e.msgstr_plural[2]!r}"
            )
        else:
            assert e.msgstr != "", f"Empty translation for {e.msgid!r}"
            if e.msgstr == e.msgid:
                if e.msgid in INTENTIONALLY_ENGLISH:
                    kept_en.append(e.msgid)
                else:
                    untranslated.append(e.msgid)

    assert not untranslated, f"Untranslated singular entries remain: {untranslated}"
    assert len(plurals) == 18, f"Expected 18 plurals, found {len(plurals)}"

    with open(mo_path, "rb") as f:
        gt = gettext.GNUTranslations(f)
    assert gt.ngettext("%1$d error repaired", "%1$d errors repaired", 2) == "تم إصلاح خطأين (%1$d)"
    assert gt.ngettext("%1$d error repaired", "%1$d errors repaired", 11) == "تم إصلاح %1$d خطأً"

    translated = len(non_header) - len(kept_en)
    print(f"PASS [po/mo] total={len(non_header)} translated={translated} intentionally_english={len(kept_en)} untranslated=0 plurals={len(plurals)}")


def check_patch() -> None:
    patch_path = os.path.join(ROOT, "upstream_patch", "bambu_arabic_upstream.patch")
    with open(patch_path, "r", encoding="utf-8") as f:
        lines = f.read().splitlines()
    assert lines, "Empty upstream patch"

    i = 0
    file_diffs = 0
    while i < len(lines):
        if lines[i].startswith("diff --git "):
            file_diffs += 1
            parts = lines[i].split()
            assert len(parts) == 4 and parts[2].startswith("a/") and parts[3].startswith("b/")
            assert parts[2][2:] == parts[3][2:], f"Mismatched diff --git pair: {lines[i]}"
            j = i + 1
            while j < len(lines) and not lines[j].startswith("--- "):
                j += 1
            assert j + 1 < len(lines) and lines[j + 1].startswith("+++ "), f"Malformed ---/+++ header in {lines[i]}"
            minus_p = lines[j][4:]
            plus_p = lines[j + 1][4:]
            if minus_p != "/dev/null":
                assert minus_p == parts[2], f"Header mismatch: {minus_p} != {parts[2]}"
            assert plus_p == parts[3], f"Header mismatch: {plus_p} != {parts[3]}"
            i = j + 2
        else:
            i += 1
    assert file_diffs >= 5, f"Too few file diffs in upstream patch: {file_diffs}"

    upstream_dir = os.path.join(ROOT, "upstream_BambuStudio")
    if os.path.isdir(os.path.join(upstream_dir, ".git")):
        pin = json.load(open(os.path.join(ROOT, ".github", "upstream-revision.json"), encoding="utf-8"))
        head = subprocess.check_output(["git", "-C", upstream_dir, "rev-parse", "HEAD"], text=True).strip()
        assert head == pin["commit"], f"Upstream checkout must match pinned revision {pin['commit']}, got {head}"
        subprocess.run(
            ["git", "-C", upstream_dir, "apply", "--check", patch_path],
            check=True,
        )
        print(f"PASS [patch] structural ({file_diffs} files) + git apply --check on upstream_BambuStudio")
    else:
        assert not os.environ.get("CI"), "CI must check out the pinned upstream revision and apply the patch"
        print(f"SKIP [patch apply] upstream checkout absent; structural validation passed ({file_diffs} files)")


def check_release_zips() -> None:
    expected = [
        ("dist/BambuStudio-Arabic-Windows.zip", ["LICENSE", "THIRD_PARTY_LICENSES.md", "MINHOOK-LICENSE.txt", "OFL.txt"]),
        ("dist/BambuStudio-Arabic-CopyToFolder.zip", ["LICENSE", "THIRD_PARTY_LICENSES.md", "MINHOOK-LICENSE.txt", "OFL.txt"]),
        ("dist/BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip", ["LICENSE", "THIRD_PARTY_LICENSES.md", "OFL.txt"]),
    ]
    for rel, reqs in expected:
        zp = os.path.join(ROOT, rel)
        assert os.path.exists(zp), f"Missing archive {zp}"
        with zipfile.ZipFile(zp) as zf:
            bad = zf.testzip()
            assert bad is None, f"Corrupt member in {rel}: {bad}"
            names = set(zf.namelist())
            for req in reqs:
                assert any(n == req or n.endswith("/" + req) for n in names), f"{rel} missing license file {req}"
            if rel == "dist/BambuStudio-Arabic-Windows.zip":
                top_items = {n.split("/")[1] for n in names if n.startswith("BambuStudio-Arabic/") and len(n.split("/")) > 1 and n.split("/")[1]}
                assert top_items == {"Install-Arabic.bat", "Uninstall-Arabic.bat", "data"}, f"Unexpected root items in installer zip: {sorted(top_items)}"
                assert "BambuStudio-Arabic/data/Recovery-Core.ps1" in names
                assert any(n.endswith("Arabic-3D-Text-Acceptance.3mf") for n in names)
                assert any(n.endswith("ACCEPTANCE.md") for n in names)
                for bat_name in ("BambuStudio-Arabic/Install-Arabic.bat", "BambuStudio-Arabic/Uninstall-Arabic.bat"):
                    bat_bytes = zf.read(bat_name)
                    assert not bat_bytes.startswith(b"\xef\xbb\xbf"), f"{bat_name} must not have UTF-8 BOM"
                    assert b"\r\n" in bat_bytes and (bat_bytes.count(b"\n") == bat_bytes.count(b"\r\n")), f"{bat_name} must use CRLF line endings"
    print("PASS [zips] integrity + full license files verified across all 3 ZIPs")


if __name__ == "__main__":
    check_po_and_mo()
    check_patch()
    check_release_zips()
    print("All Python verification checks passed.")
