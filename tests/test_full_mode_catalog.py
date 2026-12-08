from pathlib import Path
import json
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from mo_compiler import read_mo
from full_mode_catalog import build_full_catalog, read_compact_labels

def main():
    base = read_mo(str(ROOT/'translations/BambuStudio.mo'))
    labels = read_compact_labels(ROOT)
    full = read_mo(str(ROOT/'translations/BambuStudio_full.mo'))
    assert full == build_full_catalog(base, labels)
    changed = {key for key in base if base[key] != full[key]}
    assert changed == set(labels) == {'Auto Bed Leveling', 'Multi-color with external'}
    # Descriptions stay complete and continue to explain automatic leveling and
    # manual external-spool changes. Only the constrained captions are shortened.
    for key in base:
        if key not in labels: assert full[key] == base[key]
    assert full[''] == base['']
    with zipfile.ZipFile(ROOT/'dist/BambuStudio-Arabic-CopyToFolder.zip') as z:
        assert z.read('resources/i18n/ar/BambuStudio.mo') == (ROOT/'translations/BambuStudio_full.mo').read_bytes()
    with zipfile.ZipFile(ROOT/'dist/BambuStudio-Arabic-Windows.zip') as z:
        assert z.read('BambuStudio-Arabic/data/BambuStudio_full.mo') == (ROOT/'translations/BambuStudio_full.mo').read_bytes()
        assert z.read('BambuStudio-Arabic/data/BambuStudio.mo') == (ROOT/'translations/BambuStudio.mo').read_bytes()
    print('PASS [full captions] exactly two fixed-row captions changed; all descriptions, plurals and base translations preserved')

if __name__ == '__main__': main()
