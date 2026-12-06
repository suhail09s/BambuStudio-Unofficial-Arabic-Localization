"""Refresh source-backed Safe Mode fallbacks from the pinned upstream checkout.

This changes only the fallback list, never the Full Mode PO/MO or DLL.
Use --check in CI. --supplement-root supports sparse developer reference clones.
"""
from pathlib import Path
import argparse
import ast
import hashlib
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from mo_compiler import parse_po

CORE_PROGRESS = ('src/libslic3r/Print.cpp', 'src/libslic3r/PrintObject.cpp',
                 'src/libslic3r/GCode.cpp', 'src/libslic3r/Support/SupportMaterial.cpp')
GUI_NAMES = {'DailyTips', 'HintNotification', 'NotificationManager', 'SlicingProgressNotification',
             'IMSlider', 'DoubleSlider', 'Mouse3DController', '3DScene', 'Selection', 'Camera',
             'BackgroundSlicingProcess', 'GCodeViewer'}
GUI_PREFIXES = ('GL', 'ImGui', 'PartPlate')
GUI_DIRS = {'Gizmos', 'GCodeRenderer', 'Jobs'}
REQUIRED_MESSAGES = {
    # Prefixes are composed by Plater, outside the ImGui rendering translation unit.
    'Slicing', 'Slicing Plate %d', 'Generating G-code', 'Generating G-code: layer %1%',
    'Exporting G-code', 'Add plate', 'Add', 'Auto orient', 'Arrange all objects',
    'Arrange objects on selected plates', 'Split to objects', 'Split to parts',
    'Variable layer height', 'Collapse', 'Daily Tips', 'View all Daily tips',
    'For more information, please check out Wiki',
}
STRING = r'(?:u8|u|U|L)?"(?:\\.|[^"\\])*"'
TOKEN = re.compile(STRING)
COMMENTS = re.compile(STRING + r'|//[^\n]*|/\*.*?\*/', re.S)
CALL = re.compile(r'(?<!\w)(?:_u8L|_L|L|_utf8|_CTX(?:_utf8)?|_L_PLURAL(?:_UTF8)?|L_PLURAL|wxGetTranslation)\s*\(')

def cpp_messages(text):
    text = COMMENTS.sub(lambda m: ' ' if m.group().startswith(('//','/*')) else m.group(), text)
    def literal(pos):
        pieces = []
        while True:
            while pos < len(text) and text[pos].isspace(): pos += 1
            match = TOKEN.match(text, pos)
            if not match: break
            token = match.group(); token = token[token.index('"'):]
            value = ast.literal_eval(token)
            if token.isascii() and '\\x' in token:
                try: value = value.encode('latin1').decode('utf-8')
                except (UnicodeError, ValueError): pass
            pieces.append(value); pos = match.end()
        return (''.join(pieces), pos) if pieces else (None, pos)
    for call in CALL.finditer(text):
        message, end = literal(call.end())
        if message is not None: yield message
        if '_CTX' not in call.group() and end < len(text) and text[end] == ',':
            plural, _ = literal(end + 1)
            if plural is not None: yield plural

def selected_gui_files(upstream):
    gui = upstream / 'src/slic3r/GUI'
    for path in sorted(gui.rglob('*')):
        if path.suffix not in ('.cpp','.hpp','.h'): continue
        rel = path.relative_to(gui)
        if path.stem in GUI_NAMES or path.stem.startswith(GUI_PREFIXES) or any(p in GUI_DIRS for p in rel.parts[:-1]):
            yield path

def source_coverage(upstream, supplemental=None):
    sources = [(str(p.relative_to(upstream)).replace('\\','/'), p) for p in selected_gui_files(upstream)]
    for rel in CORE_PROGRESS:
        path = upstream / rel
        if not path.is_file() and supplemental: path = supplemental / rel
        if not path.is_file(): raise SystemExit(f'Missing pinned progress source: {rel}. Use a full checkout or --supplement-root.')
        sources.append((rel, path))
    coverage = {}
    for rel, path in sources:
        coverage[rel] = set(cpp_messages(path.read_text(encoding='utf-8-sig')))
    pot = upstream / 'bbl/i18n/BambuStudio.pot'
    for entry in parse_po(str(pot)):
        for comment in entry.comments:
            match = re.search(r'resources/data/((?:helio_)?hints\.ini)', comment)
            if match:
                coverage.setdefault('resources/data/' + match[1], set()).add(entry.msgid)
    coverage['Plater progress prefixes / explicit toolbar regressions'] = REQUIRED_MESSAGES
    return coverage

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--source-root', type=Path, default=ROOT/'upstream_BambuStudio')
    parser.add_argument('--supplement-root', type=Path)
    args = parser.parse_args()
    catalog = {e.msgid for e in parse_po(str(ROOT/'translations/BambuStudio_ar.po')) if not e.is_header}
    path = ROOT/'translations/imgui_ascii_keys.json'
    existing = set(json.loads(path.read_text(encoding='utf-8')))
    coverage = source_coverage(args.source_root, args.supplement_root)
    required = set().union(*(keys & catalog for keys in coverage.values()))
    missing = required - existing
    if args.check:
        if missing: raise SystemExit(f'Safe Mode fallback list misses {len(missing)} source-backed messages: {sorted(missing)[:12]!r}')
        print(f'PASS [safe coverage] {len(required)} source-backed messages, tips and toolbar labels covered')
        return
    merged = existing | required
    path.write_text(json.dumps(sorted(merged), ensure_ascii=False, indent=2)+'\n', encoding='utf-8', newline='\n')
    provenance = {'schema_version':1, 'upstream_commit':json.loads((ROOT/'.github/upstream-revision.json').read_text())['commit'],
        'policy':'Safe Mode only: unsupported ImGui/viewport text stays English; shared gettext keys also fall back in native controls.',
        'fallback_count':len(merged),
        'sources':{rel: sorted(keys & catalog) for rel,keys in sorted(coverage.items()) if keys & catalog}}
    (ROOT/'translations/safe_mode_fallback_sources.json').write_text(json.dumps(provenance, ensure_ascii=False, indent=2)+'\n', encoding='utf-8', newline='\n')
    print(f'Expanded Safe Mode fallbacks: {len(existing)} -> {len(merged)} ({len(missing)} added); Full Mode unchanged')

if __name__ == '__main__': main()
