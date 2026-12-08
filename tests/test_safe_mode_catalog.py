"""Safe renderer fallbacks, readable source formatting, and Full Mode isolation."""
from pathlib import Path
import argparse
import gettext
import io
import json
import re
import sys
import zipfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from mo_compiler import read_mo
from package_release import write_mo_bytes_map
from safe_mode_catalog import build_safe_catalog
from update_safe_mode_fallbacks import cpp_messages

ARABIC=re.compile(r'[\u0600-\u06ff\u0750-\u077f\u08a0-\u08ff\ufb50-\ufdff\ufe70-\ufeff]')
REPORTED={
    'Add plate','Add','Auto orient','Arrange all objects','Move','Rotate','Scale','Lay on face','Cut','Text','Measure',
    'Slicing',' plate %1%: ','Generating G-code','Generating G-code: layer %1%',
    'Generating walls','Generating infill toolpath','Generating support','Collapse',
    'For more information, please check out Wiki',
}

def fixture():
    return {'':read_mo(str(ROOT/'translations/BambuStudio.mo'))[''],
        'toolbar\x04Add plate':'إضافة لوح',
        'slicing_count\x04%1$d plate\x00%1$d plates':'لوحات\x00لوح\x00لوحان\x00ألواح\x00لوح\x00لوح',
        'Printer settings':'إعدادات الطابعة'}

def check_catalog(catalog):
    base=read_mo(str(ROOT/'translations/BambuStudio.mo'))
    keys=set(json.loads((ROOT/'translations/imgui_ascii_keys.json').read_text(encoding='utf-8')))
    assert REPORTED <= keys, f'Missing reported renderer keys: {REPORTED-keys}'
    for message in REPORTED:
        assert catalog[message]==message,(message,catalog.get(message))
    provenance=json.loads((ROOT/'translations/safe_mode_fallback_sources.json').read_text(encoding='utf-8'))
    tips=set().union(*(set(v) for k,v in provenance['sources'].items() if 'hints.ini' in k))
    assert len(tips)>=36
    for message in tips:assert catalog[message]==message
    assert catalog['Preferences']==base['Preferences'] and ARABIC.search(catalog['Preferences'])
    assert catalog['Printer settings']==base['Printer settings'] and ARABIC.search(catalog['Printer settings'])
    assert catalog['Filament settings']==base['Filament settings'] and ARABIC.search(catalog['Filament settings'])
    for key,value in catalog.items():
        if key and key.split('\x04',1)[-1].split('\x00',1)[0] in keys:
            assert not ARABIC.search(value),f'Unsupported renderer still gets Arabic: {key!r}'
    print(f'PASS [safe catalog] toolbar, progress fragments, {len(tips)} Daily Tips; native Arabic retained')

def check_fixture(path):
    with open(path,'rb') as f:gt=gettext.GNUTranslations(f)
    assert gt.pgettext('toolbar','Add plate')=='Add plate'
    for n in (0,1,2,3,10,11,99,100,102):
        assert gt.npgettext('slicing_count','%1$d plate','%1$d plates',n)==('%1$d plate' if n==1 else '%1$d plates')
    assert gt.gettext('Printer settings')=='إعدادات الطابعة'
    print('PASS [safe fixture] contextual keys and all six plural categories preserve English text/format fields')

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--installer-catalog',type=Path)
    parser.add_argument('--write-fixture',type=Path);parser.add_argument('--check-fixture',type=Path)
    args=parser.parse_args()
    if args.write_fixture:write_mo_bytes_map(fixture(),str(args.write_fixture));return
    if args.check_fixture:check_fixture(args.check_fixture);return
    if args.installer_catalog:check_catalog(read_mo(str(args.installer_catalog)));return
    keys=set(json.loads((ROOT/'translations/imgui_ascii_keys.json').read_text(encoding='utf-8')))
    base=read_mo(str(ROOT/'translations/BambuStudio.mo'))
    safe=build_safe_catalog(base,keys)
    check_catalog(safe)
    assert base['Add plate']!=safe['Add plate'] and ARABIC.search(base['Add plate'])
    assert base['Generating G-code']!=safe['Generating G-code']
    assert safe['']==base['']
    for key,value in base.items():
        if key and key.split('\x04',1)[-1].split('\x00',1)[0] not in keys:
            assert safe[key]==value
    custom=build_safe_catalog(fixture(),keys|{'%1$d plate'})
    assert custom['toolbar\x04Add plate']=='Add plate'
    assert custom['slicing_count\x04%1$d plate\x00%1$d plates'].split('\x00')==['%1$d plates','%1$d plate','%1$d plates','%1$d plates','%1$d plates','%1$d plates']
    assert list(cpp_messages('item.tooltip = _utf8(L("Add plate")); _u8L("Generating " "G-code"); // _L("bogus")'))==['Add plate','Generating G-code']
    with zipfile.ZipFile(ROOT/'dist/BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip') as z:
        payload=z.read('resources/i18n/tr/BambuStudio.mo')
        gt=gettext.GNUTranslations(io.BytesIO(payload))
        for message in REPORTED:assert gt.gettext(message)==message
        assert gt.gettext('Preferences')==base['Preferences']
    with zipfile.ZipFile(ROOT/'dist/BambuStudio-Arabic-CopyToFolder.zip') as z:
        assert z.read('resources/i18n/ar/BambuStudio.mo')==(ROOT/'translations/BambuStudio_full.mo').read_bytes()
    with zipfile.ZipFile(ROOT/'dist/BambuStudio-Arabic-Windows.zip') as z:
        assert z.read('BambuStudio-Arabic/data/BambuStudio.mo')==(ROOT/'translations/BambuStudio.mo').read_bytes()
    print('PASS [safe isolation] Safe Mode base and Full Mode compact catalogs are separately packaged')

if __name__=='__main__':main()
