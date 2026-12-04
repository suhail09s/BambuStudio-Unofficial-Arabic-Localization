#!/usr/bin/env python3
"""
Packages two shareable BambuStudio-Arabic release archives (zero developer tools needed):
1. BambuStudio-Arabic-Windows.zip       - Interactive GUI Installer + Font & 36-Keyword Customizer
2. BambuStudio-Arabic-CopyToFolder.zip  - Zero-script drag-and-drop files to copy into Bambu Studio folder
"""

from __future__ import annotations

import json
import os
import shutil
import struct
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mo_compiler import read_mo


def write_mo_bytes_map(entries_map: dict[str, str], mo_path: str) -> None:
    catalog = sorted(
        ((k.encode("utf-8"), v.encode("utf-8")) for k, v in entries_map.items()),
        key=lambda item: item[0],
    )
    n = len(catalog)
    orig_table_off = 28
    trans_table_off = orig_table_off + n * 8
    cur_orig_off = trans_table_off + n * 8
    orig_entries = bytearray()
    trans_entries = bytearray()
    orig_data = bytearray()
    trans_data = bytearray()
    for ob, _ in catalog:
        orig_entries += struct.pack("<II", len(ob), cur_orig_off)
        orig_data += ob + b"\x00"
        cur_orig_off += len(ob) + 1
    cur_trans_off = cur_orig_off
    for _, tb in catalog:
        trans_entries += struct.pack("<II", len(tb), cur_trans_off)
        trans_data += tb + b"\x00"
        cur_trans_off += len(tb) + 1
    os.makedirs(os.path.dirname(os.path.abspath(mo_path)), exist_ok=True)
    with open(mo_path, "wb") as f:
        f.write(struct.pack("<7I", 0x950412DE, 0, n, orig_table_off, trans_table_off, 0, 0))
        f.write(orig_entries)
        f.write(trans_entries)
        f.write(orig_data)
        f.write(trans_data)


def zip_dir(src_dir: str, zip_path: str, base_for_arc: str) -> None:
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for dirpath, _, filenames in os.walk(src_dir):
            for fn in sorted(filenames):
                full = os.path.join(dirpath, fn)
                arc = os.path.relpath(full, base_for_arc)
                zf.write(full, arc)


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    stage = os.path.join(root, "dist", "BambuStudio-Arabic")
    if os.path.exists(stage):
        shutil.rmtree(stage)
    os.makedirs(os.path.join(stage, "fonts"), exist_ok=True)

    copies = [
        ("Install-Arabic.bat", "Install-Arabic.bat"),
        ("Install-Arabic.ps1", "Install-Arabic.ps1"),
        ("Uninstall-Arabic.ps1", "Uninstall-Arabic.ps1"),
        ("README.md", "README.md"),
        ("LICENSE", "LICENSE"),
        ("THIRD_PARTY_LICENSES.md", "THIRD_PARTY_LICENSES.md"),
        ("SECURITY.md", "SECURITY.md"),
        (os.path.join("runtime_hook", "build", "dbgeng.dll"), "dbgeng.dll"),
        (os.path.join("translations", "BambuStudio.mo"), "BambuStudio.mo"),
        (os.path.join("translations", "BambuStudio_ar.po"), "BambuStudio_ar.po"),
        (os.path.join("translations", "web_text_ar.json"), "web_text_ar.json"),
        (os.path.join("translations", "device_page_html_ar.json"), "device_page_html_ar.json"),
        (os.path.join("translations", "keywords_glossary.json"), "keywords_glossary.json"),
        (os.path.join("translations", "imgui_ascii_keys.json"), "imgui_ascii_keys.json"),
        (os.path.join("assets", "fonts", "NotoSansArabic-Regular.ttf"), os.path.join("fonts", "NotoSansArabic-Regular.ttf")),
        (os.path.join("assets", "fonts", "NotoSansArabic-Bold.ttf"), os.path.join("fonts", "NotoSansArabic-Bold.ttf")),
    ]
    for src_rel, dst_rel in copies:
        src = os.path.join(root, src_rel)
        dst = os.path.join(stage, dst_rel)
        if not os.path.exists(src):
            raise FileNotFoundError(f"Missing required artifact: {src}")
        shutil.copy2(src, dst)

    zip_installer = os.path.join(root, "dist", "BambuStudio-Arabic-Windows.zip")
    zip_dir(stage, zip_installer, os.path.join(root, "dist"))

    # 2. Portable Copy-to-Folder package (no installer script required)
    copy_stage = os.path.join(root, "dist", "BambuStudio-Arabic-CopyToFolder")
    if os.path.exists(copy_stage):
        shutil.rmtree(copy_stage)
    os.makedirs(os.path.join(copy_stage, "resources", "i18n", "ar"), exist_ok=True)
    os.makedirs(os.path.join(copy_stage, "resources", "fonts"), exist_ok=True)
    os.makedirs(os.path.join(copy_stage, "resources", "web", "device_page_html", "locales"), exist_ok=True)

    shutil.copy2(os.path.join(root, "runtime_hook", "build", "dbgeng.dll"), os.path.join(copy_stage, "dbgeng.dll"))
    shutil.copy2(os.path.join(root, "translations", "BambuStudio.mo"), os.path.join(copy_stage, "resources", "i18n", "ar", "BambuStudio.mo"))
    for fn in ("NotoSansArabic-Regular.ttf", "NotoSansArabic-Bold.ttf"):
        shutil.copy2(os.path.join(root, "assets", "fonts", fn), os.path.join(copy_stage, "resources", "fonts", fn))

    with open(os.path.join(copy_stage, "bambu_arabic.ini"), "w", encoding="utf-8") as f:
        f.write(
            "# BambuStudio-Arabic Portable Defaults (Segoe UI 110%)\r\n"
            "enabled=1\r\n"
            "logging=0\r\n"
            "bidi_shaping=1\r\n"
            "font_scale=1.10\r\n"
            "font_regular=segoeui.ttf\r\n"
            "font_bold=segoeuib.ttf\r\n"
            "web_rtl=1\r\n"
        )

    dev_json = open(os.path.join(root, "translations", "device_page_html_ar.json"), "r", encoding="utf-8").read()
    # Validate JSON before embedding
    json.loads(dev_json)
    for code in ("ar", "ar_SA"):
        with open(os.path.join(copy_stage, "resources", "web", "device_page_html", "locales", f"{code}.js"), "w", encoding="utf-8") as f:
            f.write(f'// Generated by BambuStudio-Arabic.\nwindow.BBL.i18n.register("{code}", {dev_json});\n')

    with open(os.path.join(copy_stage, "README-COPY-FIRST.txt"), "w", encoding="utf-8") as f:
        f.write(
            "=== BambuStudio-Arabic (نسخة النسخ المباشر بدون مثبّت / No-Installer Copy Version) ===\n\n"
            "1. أغلق برنامج Bambu Studio تماماً.\n"
            "   Close Bambu Studio completely.\n\n"
            "2. انسخ محتويات هذا المجلد (dbgeng.dll + bambu_arabic.ini + مجلد resources)\n"
            "   والصقها داخل مجلد التثبيت: C:\\Program Files\\Bambu Studio\\\n"
            "   Copy all files inside this folder into C:\\Program Files\\Bambu Studio\\\n"
            "   (لا يتم استبدال أي ملف تنفيذي أصلي — لن يتأثر التوقيع الرقمي للبرنامج).\n\n"
            "3. افتح Bambu Studio -> التفضيلات (Preferences) -> اللغة (Language) -> اختر 'العربية' ثم أعد التشغيل.\n"
            "   Open Bambu Studio -> Preferences -> Language -> select Arabic, then restart.\n\n"
            "مهم في حال ظهر خطأ 0xc0e90002 (Smart App Control):\n"
            "- ويندوز 11 في بعض الأجهزة يمنع أي DLL غير موقّع. إذا ظهر لك خطأ 0xc0e90002، استخدم:\n"
            "  * BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip (بدون أي ملف DLL إطلاقاً)، أو\n"
            "  * شغّل Install-Arabic.bat وفعّل خيار 'الوضع الآمن بدون dbgeng.dll'، أو\n"
            "  * عطّل Smart App Control من: أمن ويندوز -> التحكم في التطبيقات والمتصفح -> Smart App Control -> Off.\n"
        )

    zip_copy = os.path.join(root, "dist", "BambuStudio-Arabic-CopyToFolder.zip")
    zip_dir(copy_stage, zip_copy, copy_stage)

    # 3. Zero-DLL Safe Copy-to-Folder package (works even with Smart App Control ON -> bypasses 0xc0e90002)
    safe_stage = os.path.join(root, "dist", "BambuStudio-Arabic-CopyToFolder-SafeNoDLL")
    if os.path.exists(safe_stage):
        shutil.rmtree(safe_stage)
    os.makedirs(os.path.join(safe_stage, "resources", "i18n", "tr"), exist_ok=True)
    os.makedirs(os.path.join(safe_stage, "resources", "web", "device_page_html", "locales"), exist_ok=True)

    imgui_keys = set(json.loads(open(os.path.join(root, "translations", "imgui_ascii_keys.json"), "r", encoding="utf-8").read()))
    base_entries = read_mo(os.path.join(root, "translations", "BambuStudio.mo"))
    safe_entries = {k: (k if (k and k in imgui_keys) else v) for k, v in base_entries.items()}
    write_mo_bytes_map(safe_entries, os.path.join(safe_stage, "resources", "i18n", "tr", "BambuStudio.mo"))

    with open(os.path.join(safe_stage, "resources", "web", "device_page_html", "locales", "tr_TR.js"), "w", encoding="utf-8") as f:
        f.write(f'// Generated by BambuStudio-Arabic (SafeNoDLL Mode).\nwindow.BBL.i18n.register("tr_TR", {dev_json});\n')

    with open(os.path.join(safe_stage, "README-SAFE-COPY.txt"), "w", encoding="utf-8") as f:
        f.write(
            "=== BambuStudio-Arabic (الوضع الآمن بدون DLL — حل خطأ 0xc0e90002) ===\n\n"
            "هذه النسخة لا تحتوي على أي ملف DLL ولا تتأثر بحماية Smart App Control في ويندوز 11.\n\n"
            "1. أغلق Bambu Studio تماماً.\n"
            "2. انسخ مجلد resources وألصقه داخل C:\\Program Files\\Bambu Studio\\ ووافق على استبدال ملفات اللغة التركية (tr).\n"
            "3. افتح Bambu Studio -> التفضيلات (Preferences) -> اللغة (Language) -> اختر 'Türkçe' ثم أعد تشغيل البرنامج.\n"
            "   ستظهر القوائم والإعدادات والشريط الجانبي باللغة العربية مع بقاء نصوص العرض ثلاثي الأبعاد بالإنجليزية.\n\n"
            "Safe Mode (No DLL — works with Windows 11 Smart App Control ON):\n"
            "1. Close Bambu Studio.\n"
            "2. Copy 'resources' into C:\\Program Files\\Bambu Studio\\ (overwrites 'tr' slot).\n"
            "3. Open Bambu Studio -> Preferences -> Language -> pick 'Türkçe', then restart.\n"
        )

    zip_safe = os.path.join(root, "dist", "BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip")
    zip_dir(safe_stage, zip_safe, safe_stage)

    print(f"Packaged installer zip:      {zip_installer} ({os.path.getsize(zip_installer) // 1024} KB)")
    print(f"Packaged copy-only zip:      {zip_copy} ({os.path.getsize(zip_copy) // 1024} KB)")
    print(f"Packaged safe No-DLL zip:    {zip_safe} ({os.path.getsize(zip_safe) // 1024} KB)")


if __name__ == "__main__":
    main()
