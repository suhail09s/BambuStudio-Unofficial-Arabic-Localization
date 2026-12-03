#!/usr/bin/env python3
"""
Assembles translated workflow batches into:
  - translations/BambuStudio_ar.po
  - translations/BambuStudio.mo
  - translations/web_text_ar.json
  - translations/device_page_html_ar.json
"""

from __future__ import annotations

import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mo_compiler import compile_mo, parse_po, write_po

PLACEHOLDER_RE = re.compile(r"%\d+%|\{\{[^}]+\}\}|%%|(?<!\d)%[-+0#]*\d*(?:\.\d+)?[hlLz]*[diouxXeEfFgGaAcspn]")


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "scratch", "translate_out")
    trans_dir = os.path.join(root, "translations")
    os.makedirs(trans_dir, exist_ok=True)

    # 1. Load all translated POT batches
    ar_by_idx = {}
    for p in sorted(glob.glob(os.path.join(out_dir, "pot_*.json"))):
        with open(p, "r", encoding="utf-8") as f:
            for row in json.load(f):
                ar_by_idx[row["i"]] = row

    pot_path = os.path.join(root, "upstream_BambuStudio", "bbl", "i18n", "BambuStudio.pot")
    pot_entries = parse_po(pot_path)

    po_entries = []
    pot_idx = 0
    translated_count = 0
    total_count = 0
    placeholder_mismatches = 0

    for e in pot_entries:
        if e.is_header:
            e.comments = [
                "# Arabic translation for Bambu Studio.",
                "# Copyright (C) BambuStudio-Arabic Contributors",
                "# This file is distributed under the same license as Bambu Studio.",
                "#",
            ]
            e.msgstr = (
                "Project-Id-Version: Bambu Studio\n"
                "Report-Msgid-Bugs-To: \n"
                "POT-Creation-Date: 2026-11-24 12:12+0800\n"
                "PO-Revision-Date: 2026-12-03 23:55+0300\n"
                "Last-Translator: BambuStudio-Arabic\n"
                "Language-Team: Arabic <ar>\n"
                "Language: ar\n"
                "MIME-Version: 1.0\n"
                "Content-Type: text/plain; charset=UTF-8\n"
                "Content-Transfer-Encoding: 8bit\n"
                "Plural-Forms: nplurals=6; plural=n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5;\n"
            )
            po_entries.append(e)
            continue

        total_count += 1
        row = ar_by_idx.get(pot_idx, {})
        ar_text = row.get("ar", "").strip()
        if not ar_text:
            ar_text = e.msgid
        else:
            # Verify placeholders
            if sorted(PLACEHOLDER_RE.findall(e.msgid)) != sorted(PLACEHOLDER_RE.findall(ar_text)):
                placeholder_mismatches += 1
                ar_text = e.msgid
            else:
                translated_count += 1

        # Remove #, fuzzy if present
        e.comments = [c for c in e.comments if "fuzzy" not in c]

        if e.msgid_plural is not None:
            ar_pl = row.get("ar_plural", "").strip() or ar_text
            if sorted(PLACEHOLDER_RE.findall(e.msgid_plural)) != sorted(PLACEHOLDER_RE.findall(ar_pl)):
                ar_pl = ar_text
            e.msgstr_plural = {
                0: ar_text,
                1: ar_text,
                2: ar_pl,
                3: ar_pl,
                4: ar_pl,
                5: ar_text,
            }
        else:
            e.msgstr = ar_text

        po_entries.append(e)
        pot_idx += 1

    po_out = os.path.join(trans_dir, "BambuStudio_ar.po")
    mo_out = os.path.join(trans_dir, "BambuStudio.mo")
    write_po(po_entries, po_out)
    compiled = compile_mo(po_out, mo_out)
    print(f"PO: {po_out} ({translated_count}/{total_count} translated, {placeholder_mismatches} placeholder fallbacks)")
    print(f"MO: {mo_out} ({compiled} entries compiled)")

    # 2. Web text.js JSON
    with open(os.path.join(out_dir, "web_text.json"), "r", encoding="utf-8") as f:
        web_rows = json.load(f)
    web_map = {r["k"]: r["ar"] for r in web_rows if r.get("ar")}
    web_out = os.path.join(trans_dir, "web_text_ar.json")
    with open(web_out, "w", encoding="utf-8") as f:
        json.dump(web_map, f, ensure_ascii=False, indent=2)
    print(f"Web text: {web_out} ({len(web_map)} entries)")

    # 3. Device HTML JSON
    with open(os.path.join(out_dir, "dev_html.json"), "r", encoding="utf-8") as f:
        dev_rows = json.load(f)
    dev_map = {r["k"]: r["ar"] for r in dev_rows if r.get("ar")}
    dev_out = os.path.join(trans_dir, "device_page_html_ar.json")
    with open(dev_out, "w", encoding="utf-8") as f:
        json.dump(dev_map, f, ensure_ascii=False, indent=2)
    print(f"Device HTML: {dev_out} ({len(dev_map)} entries)")


if __name__ == "__main__":
    main()
