#!/usr/bin/env python3
"""
Pure-Python GNU gettext (.po <-> .mo) compiler and .pot merger for BambuStudio-Arabic.

Zero external dependencies (no msgfmt/gettext installation required).
Supports msgctxt, msgid_plural, multi-line strings, C escapes, and future .pot merging.
"""

from __future__ import annotations

import argparse
import os
import re
import struct
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple


@dataclass
class PoEntry:
    comments: List[str] = field(default_factory=list)
    msgctxt: Optional[str] = None
    msgid: str = ""
    msgid_plural: Optional[str] = None
    msgstr: str = ""
    msgstr_plural: Dict[int, str] = field(default_factory=dict)
    has_msgid: bool = False

    @property
    def key(self) -> Tuple[Optional[str], str]:
        return (self.msgctxt, self.msgid)

    @property
    def is_header(self) -> bool:
        return self.has_msgid and self.msgctxt is None and self.msgid == ""

    @property
    def is_fuzzy(self) -> bool:
        return any(c.startswith("#,") and "fuzzy" in c for c in self.comments)

    def has_translation(self) -> bool:
        if self.msgid_plural is not None:
            return any(bool(v) for v in self.msgstr_plural.values())
        return bool(self.msgstr)


_UNESCAPE_MAP = {
    "n": "\n",
    "r": "\r",
    "t": "\t",
    "\\": "\\",
    '"': '"',
    "a": "\a",
    "b": "\b",
    "f": "\f",
    "v": "\v",
}


def unescape_po(s: str) -> str:
    out: List[str] = []
    i = 0
    n = len(s)
    while i < n:
        ch = s[i]
        if ch == "\\" and i + 1 < n:
            nxt = s[i + 1]
            if nxt in _UNESCAPE_MAP:
                out.append(_UNESCAPE_MAP[nxt])
                i += 2
                continue
            if nxt == "x" and i + 3 < n:
                try:
                    out.append(chr(int(s[i + 2 : i + 4], 16)))
                    i += 4
                    continue
                except ValueError:
                    pass
        out.append(ch)
        i += 1
    return "".join(out)


def escape_po(s: str) -> str:
    return (
        s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\t", "\\t")
        .replace("\r", "\\r")
        .replace("\n", "\\n")
    )


def format_po_string(prefix: str, val: str) -> List[str]:
    if "\n" not in val:
        return [f'{prefix} "{escape_po(val)}"']
    lines = [f'{prefix} ""']
    parts = val.split("\n")
    for idx, part in enumerate(parts):
        suffix = "\n" if idx < len(parts) - 1 else ""
        text = part + suffix
        if text or idx < len(parts) - 1:
            lines.append(f'"{escape_po(text)}"')
    return lines


def parse_po(path: str) -> List[PoEntry]:
    entries: List[PoEntry] = []
    cur = PoEntry()
    field_name: Optional[str] = None
    plural_idx: Optional[int] = None
    in_entry = False

    def flush():
        nonlocal cur, field_name, plural_idx, in_entry
        if in_entry and cur.has_msgid:
            entries.append(cur)
        cur = PoEntry()
        field_name = None
        plural_idx = None
        in_entry = False

    with open(path, "r", encoding="utf-8-sig") as f:
        for raw_line in f:
            line = raw_line.rstrip("\r\n")
            stripped = line.strip()
            if not stripped:
                flush()
                continue
            if stripped.startswith("#"):
                if in_entry and cur.has_msgid:
                    flush()
                cur.comments.append(line)
                in_entry = True
                continue

            in_entry = True
            if stripped.startswith("msgctxt "):
                field_name = "msgctxt"
                val = stripped[8:].strip()[1:-1]
                cur.msgctxt = unescape_po(val)
            elif stripped.startswith("msgid_plural "):
                field_name = "msgid_plural"
                val = stripped[13:].strip()[1:-1]
                cur.msgid_plural = unescape_po(val)
            elif stripped.startswith("msgid "):
                field_name = "msgid"
                val = stripped[6:].strip()[1:-1]
                cur.msgid = unescape_po(val)
                cur.has_msgid = True
            elif stripped.startswith("msgstr["):
                m = re.match(r"msgstr\[(\d+)\]\s+\"(.*)\"$", stripped)
                if not m:
                    raise ValueError(f"Malformed msgstr[n] line: {line}")
                field_name = "msgstr_plural"
                plural_idx = int(m.group(1))
                cur.msgstr_plural[plural_idx] = unescape_po(m.group(2))
            elif stripped.startswith("msgstr "):
                field_name = "msgstr"
                val = stripped[7:].strip()[1:-1]
                cur.msgstr = unescape_po(val)
            elif stripped.startswith('"') and stripped.endswith('"'):
                chunk = unescape_po(stripped[1:-1])
                if field_name == "msgctxt":
                    cur.msgctxt = (cur.msgctxt or "") + chunk
                elif field_name == "msgid":
                    cur.msgid += chunk
                elif field_name == "msgid_plural":
                    cur.msgid_plural = (cur.msgid_plural or "") + chunk
                elif field_name == "msgstr":
                    cur.msgstr += chunk
                elif field_name == "msgstr_plural" and plural_idx is not None:
                    cur.msgstr_plural[plural_idx] = cur.msgstr_plural.get(plural_idx, "") + chunk
            else:
                raise ValueError(f"Unexpected line in PO file {path}: {line}")
    flush()
    return entries


def write_po(entries: List[PoEntry], path: str) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        for i, e in enumerate(entries):
            if i > 0:
                f.write("\n")
            for c in e.comments:
                f.write(c + "\n")
            if e.msgctxt is not None:
                for ln in format_po_string("msgctxt", e.msgctxt):
                    f.write(ln + "\n")
            for ln in format_po_string("msgid", e.msgid):
                f.write(ln + "\n")
            if e.msgid_plural is not None:
                for ln in format_po_string("msgid_plural", e.msgid_plural):
                    f.write(ln + "\n")
                for idx in sorted(e.msgstr_plural.keys()):
                    for ln in format_po_string(f"msgstr[{idx}]", e.msgstr_plural[idx]):
                        f.write(ln + "\n")
            else:
                for ln in format_po_string("msgstr", e.msgstr):
                    f.write(ln + "\n")


def compile_mo(po_path: str, mo_path: str) -> int:
    entries = parse_po(po_path)
    catalog_map: Dict[bytes, bytes] = {}

    for e in entries:
        if e.is_header:
            if e.msgstr and b"" not in catalog_map:
                catalog_map[b""] = e.msgstr.encode("utf-8")
            continue
        if e.is_fuzzy or not e.has_translation():
            continue

        orig_str = e.msgid
        if e.msgctxt is not None:
            orig_str = f"{e.msgctxt}\x04{orig_str}"

        if e.msgid_plural is not None:
            orig_bytes = f"{orig_str}\x00{e.msgid_plural}".encode("utf-8")
            max_idx = max(e.msgstr_plural.keys()) if e.msgstr_plural else 0
            forms = [e.msgstr_plural.get(k, "") for k in range(max_idx + 1)]
            trans_bytes = "\x00".join(forms).encode("utf-8")
        else:
            orig_bytes = orig_str.encode("utf-8")
            trans_bytes = e.msgstr.encode("utf-8")

        if orig_bytes not in catalog_map:
            catalog_map[orig_bytes] = trans_bytes

    catalog = sorted(catalog_map.items(), key=lambda item: item[0])
    n = len(catalog)
    header_size = 28
    orig_table_off = header_size
    trans_table_off = orig_table_off + n * 8
    data_off = trans_table_off + n * 8

    orig_entries = bytearray()
    trans_entries = bytearray()
    orig_data = bytearray()
    trans_data = bytearray()

    cur_orig_off = data_off
    for orig_b, _ in catalog:
        orig_entries += struct.pack("<II", len(orig_b), cur_orig_off)
        orig_data += orig_b + b"\x00"
        cur_orig_off += len(orig_b) + 1

    cur_trans_off = cur_orig_off
    for _, trans_b in catalog:
        trans_entries += struct.pack("<II", len(trans_b), cur_trans_off)
        trans_data += trans_b + b"\x00"
        cur_trans_off += len(trans_b) + 1

    os.makedirs(os.path.dirname(os.path.abspath(mo_path)), exist_ok=True)
    with open(mo_path, "wb") as f:
        f.write(struct.pack("<7I", 0x950412DE, 0, n, orig_table_off, trans_table_off, 0, 0))
        f.write(orig_entries)
        f.write(trans_entries)
        f.write(orig_data)
        f.write(trans_data)
    return n


def read_mo(mo_path: str) -> Dict[str, str]:
    with open(mo_path, "rb") as f:
        data = f.read()
    magic, rev, n, orig_off, trans_off = struct.unpack("<5I", data[:20])
    if magic != 0x950412DE:
        raise ValueError(f"Unsupported MO magic: {hex(magic)}")
    res: Dict[str, str] = {}
    for i in range(n):
        olen, ooff = struct.unpack("<2I", data[orig_off + i * 8 : orig_off + i * 8 + 8])
        tlen, toff = struct.unpack("<2I", data[trans_off + i * 8 : trans_off + i * 8 + 8])
        orig = data[ooff : ooff + olen].decode("utf-8", errors="replace")
        trans = data[toff : toff + tlen].decode("utf-8", errors="replace")
        res[orig] = trans
    return res


def merge_pot(old_po_path: str, pot_path: str, out_po_path: str) -> Tuple[int, int]:
    old_entries = parse_po(old_po_path)
    pot_entries = parse_po(pot_path)

    old_map: Dict[Tuple[Optional[str], str], PoEntry] = {}
    old_header: Optional[PoEntry] = None
    for e in old_entries:
        if e.is_header:
            old_header = e
        else:
            old_map[e.key] = e

    merged: List[PoEntry] = []
    preserved = 0
    untranslated = 0

    for pe in pot_entries:
        if pe.is_header:
            merged.append(old_header if old_header else pe)
            continue
        prev = old_map.get(pe.key)
        if prev and prev.has_translation():
            new_e = PoEntry(
                comments=[c for c in pe.comments] or prev.comments,
                msgctxt=pe.msgctxt,
                msgid=pe.msgid,
                msgid_plural=pe.msgid_plural,
            )
            if pe.msgid_plural is not None:
                for idx in range(6):
                    new_e.msgstr_plural[idx] = prev.msgstr_plural.get(idx, prev.msgstr or "")
            else:
                new_e.msgstr = prev.msgstr
            merged.append(new_e)
            preserved += 1
        else:
            if pe.msgid_plural is not None:
                for idx in range(6):
                    pe.msgstr_plural.setdefault(idx, "")
            merged.append(pe)
            untranslated += 1

    write_po(merged, out_po_path)
    return preserved, untranslated


def main() -> None:
    parser = argparse.ArgumentParser(description="Pure-Python gettext .po/.mo compiler and .pot merger")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_comp = sub.add_parser("compile", help="Compile .po to .mo")
    p_comp.add_argument("po", help="Input .po file")
    p_comp.add_argument("mo", help="Output .mo file")

    p_merge = sub.add_parser("merge", help="Merge existing .po with a new .pot template")
    p_merge.add_argument("old_po", help="Existing translated .po file")
    p_merge.add_argument("pot", help="New .pot template file")
    p_merge.add_argument("out_po", help="Output merged .po file")

    p_stat = sub.add_parser("stats", help="Show translation coverage statistics")
    p_stat.add_argument("po", help="Input .po file")

    args = parser.parse_args()
    if args.cmd == "compile":
        count = compile_mo(args.po, args.mo)
        print(f"Compiled {count} entries -> {args.mo}")
    elif args.cmd == "merge":
        kept, missing = merge_pot(args.old_po, args.pot, args.out_po)
        print(f"Merged -> {args.out_po}: {kept} preserved, {missing} untranslated")
    elif args.cmd == "stats":
        entries = [e for e in parse_po(args.po) if not e.is_header]
        done = sum(1 for e in entries if e.has_translation() and not e.is_fuzzy)
        print(f"{args.po}: {done}/{len(entries)} translated ({done * 100.0 / max(1, len(entries)):.1f}%)")


if __name__ == "__main__":
    main()
