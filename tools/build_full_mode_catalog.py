from pathlib import Path
import argparse
from mo_compiler import read_mo
from full_mode_catalog import build_full_catalog, read_compact_labels
from package_release import write_mo_bytes_map

def main():
    parser = argparse.ArgumentParser(description='Build Full Mode captions without changing Safe Mode')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    target = root / 'translations/BambuStudio_full.mo'
    expected = build_full_catalog(read_mo(str(root/'translations/BambuStudio.mo')), read_compact_labels(root))
    if args.check:
        if not target.is_file() or read_mo(str(target)) != expected:
            raise SystemExit('Full Mode catalog is stale; run tools/build_full_mode_catalog.py')
        print('PASS [full captions] generated catalog matches compact captions; base catalog untouched')
    else:
        write_mo_bytes_map(expected, str(target))
        print(f'Built {target.name} with {len(read_compact_labels(root))} concise native captions')

if __name__ == '__main__': main()
