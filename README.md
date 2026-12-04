# التعريب غير الرسمي لبرنامج Bambu Studio — Unofficial Arabic Localization

واجهة عربية شاملة (غير رسمية ومجتمعية) لبرنامج **Bambu Studio** على نظام ويندوز، مصممة لتكون **آمنة، قابلة للتخصيص، وسهلة التثبيت أو النسخ المباشر** دون أي تعديل على الملفات التنفيذية الأصلية للبرنامج.

> **تنويه:** هذا مشروع مجتمعي **غير رسمي** وغير تابع لشركة Bambu Lab.

[![بناء حزمة ويندوز](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6)](#طرق-التثبيت-السهلة)
[![بدون تعديل الملفات الأصلية](https://img.shields.io/badge/Signed%20Binaries-Preserved-00AE42)](#الأمان-والشفافية)
[![الترخيص](https://img.shields.io/badge/License-AGPL--3.0-blue)](LICENSE)

---

## المميزات الرئيسية

- **تغطية شاملة لواجهة Bambu Studio (`6,516` سلسلة نصية — منها `6,467` مترجمة، و`49` رموز ووحدات واختصارات لوحة مفاتيح مُبقاة بالإنجليزية عمداً، مع `0` نصوص شرح غير مترجمة، وصيغ الجمع العربية الست)**: تشمل القوائم الرئيسية، التفضيلات، شريط العمليات، نوافذ الطابعة والأخطاء (HMS)، وصفحة البداية والأجهزة.
- **دعم العربية داخل واجهة العرض ثلاثي الأبعاد (Dear ImGui) وأداة النص ثلاثي الأبعاد (3D Text Tool)**: ربط الحروف العربية واتجاه اليمين إلى اليسار (BiDi + RTL) في التلميحات والقوائم وصندوق كتابة النص ثلاثي الأبعاد والمجسم المطبوع نفسه، مع الحفاظ على تماسك المسارات، أسماء الملفات (`.3mf`)، التسميات المختلطة (`PLA 1`)، والأرقام العشرية والنسب المئوية.
- **نسخة البرنامج المختبرة**: مُختبر ومتوافق مع **Bambu Studio `02.09.02.63` و `02.09.01.70` (Windows x64)** مع آلية اكتشاف آمنة ترفض التفعيل دون تعارض إذا تغيرت بنية الإصدار.
- **قراءة أوضح للخطوط**: ضبط **`Segoe UI` بحجم `110%`** كخيار افتراضي، مع مقاسات مرنة من **`75%` إلى `160%`** أو اختيار خط مخصص (مثل `Noto Sans Arabic` أو `Tahoma` أو أي ملف `.ttf`).
- **تخصيص 48 مصطلح طباعة ثلاثية الأبعاد + النطق الصوتي**:
  - حافظ على الترجمة العربية الافتراضية، أو اختر **النطق الصوتي العربي** (مثل: `سيم` لـ *Seam*، `إكسترودر` لـ *Extruder*، `فيلامنت` لـ *Filament*، `نوزل` لـ *Nozzle*، `أوبجكت` لـ *Object*)، أو مرادفاً شائعاً (مثل `غرزة / غرز`، `قطعة / قطع` أو `كائن / كائنات`، `عرض / ثخانة`)، أو الإبقاء بالإنجليزية، أو إدخال **نص مخصص (مفرد / جمع)** مع دعم البحث الفوري وأزرار التبديل الجماعي.
- **صديق للتحديثات ومجاني بالكامل**: بدون أي متطلبات برمجية مسبقة (لا يحتاج Python أو أدوات تطوير على جهاز المستخدم).

---

## لقطات شاشة

### واجهة Bambu Studio باللغة العربية
![واجهة Bambu Studio العربية](docs/screenshots/bambu-arabic-ui.png)

### المثبّت بنقرة واحدة — اختيار الخطوط والحجم (`Segoe UI 110%`)
![تبويب التثبيت والخطوط](docs/screenshots/installer-fonts.png)

### تخصيص 48 مصطلح طباعة (الافتراضي، مرادفات عربية، نطق صوتي، ومخصص)
![تبويب مصطلحات الطباعة](docs/screenshots/installer-keywords.png)

---

## طرق التثبيت السهلة

اختر إحدى الطريقتين التاليتين من صفحة [الإصدارات (Releases)](../../releases):

### الطريقة الأولى: المثبّت بنقرة واحدة (مُوصى به — يدعم التخصيص الكامل)
1. أغلق **Bambu Studio** تماماً.
2. نزّل ملف **`BambuStudio-Arabic-Windows.zip`** وفك الضغط عنه *(تنبيه: في حال ظهرت رسالة حماية، اضغط بزر الفأرة الأيمن على ملف الـ ZIP ← خصائص ← إلغاء الحظر Unblock قبل فك الضغط)*.
3. شغّل **`Install-Arabic.bat`** لتفتح لك نافذة عربية/إنجليزية تتيح لك:
   - تغيير الخط والمقاس (`75%`–`160%`).
   - تخصيص 48 مصطلح طباعة أو تفعيل **نطق عربي للكل (صوتي)**.
   - تفعيل اتجاه RTL في صفحة البداية والأجهزة، وتعيين العربية لغةً افتراضية تلقائياً.
4. اضغط **تثبيت / تحديث التعريب** (وافق على نافذة صلاحيات المسؤول UAC)، ثم شغّل **Bambu Studio**.

### الطريقة الثانية: النسخ المباشر بدون مثبّت (نسخ ولصق في المجلد)
لمن يفضّل عدم تشغيل أي ملفات `.bat` أو سكربتات:
1. أغلق **Bambu Studio** تماماً.
2. نزّل ملف **`BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip`** *(للوضع الآمن المتوافق مع Smart App Control)* أو **`BambuStudio-Arabic-CopyToFolder.zip`** *(للتعريب الكامل بما يشمل العرض ثلاثي الأبعاد)*.
3. **تنبيه مهم عند الانتقال من النسخة الكاملة إلى `SafeNoDLL`:** لصق حزمة `SafeNoDLL` لا يحذف ملف `dbgeng.dll` القديم تلقائياً؛ احذف `dbgeng.dll` يدوياً من مجلد Bambu Studio أولاً، كما أن النسخ اليدوي يستبدل ملفات اللغة التركية (`tr`) دون إنشاء نسخ احتياطية *(للإزالة والاسترجاع التلقائي يُنصح باستخدام `Install-Arabic.bat`)*.
4. انسخ محتويات المجلد والصقها داخل مجلد تثبيت Bambu Studio (عادةً `C:\Program Files\Bambu Studio\`).
5. افتح **Bambu Studio** ← **Preferences (التفضيلات)** ← **Language (اللغة)** ← اختر **العربية** (أو **Türkçe** لنسخة الوضع الآمن بدون DLL) ثم أعد تشغيل البرنامج.

*(ملاحظة: الطريقة الأولى عبر `Install-Arabic.bat` تمنحك التخصيص الكامل للخطوط والمصطلحات، وتدير سجل الملكية `arabic_manifest.json` والنسخ الاحتياطية الواعية بالإصدار للاسترجاع النظيف).*

### حل خطأ `0xc0e90002` (Smart App Control) على ويندوز 11
إذا ظهرت رسالة `dbgeng.dll ... Error status 0xc0e90002` فهذا يعني أن حماية **Smart App Control** في ويندوز 11 تمنع ملفات DLL غير الموقّعة تجارياً. للحفاظ على حماية نظامك دون تعطيل إعدادات الأمان:
- شغّل `Install-Arabic.bat` وفعّل خيار **«الوضع الآمن بدون مكتبة dbgeng.dll»** (سيزيل المثبّت `dbgeng.dll` تلقائياً، ويكتشف الحالة، ويعرّب القوائم والإعدادات والويب مع إبقاء نصوص 3D بالإنجليزية دون ظهور `????`).
- أو استخدم حزمة **`BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip`** بعد حذف أي ملف `dbgeng.dll` سابق من مجلد Bambu Studio.

---

## خيارات التخصيص

| الخيار | التفاصيل | أين يُحفظ؟ |
| --- | --- | --- |
| **الخط والحجم (3D)** | `Segoe UI` (`110%` افتراضي)، `Noto Sans Arabic`، `Tahoma`، `Arial`، أو أي ملف `.ttf` بمقياس `75%`–`160%` | `%APPDATA%\BambuStudio\arabic_addon.ini` |
| **مصطلحات الطباعة (48)** | افتراضي / نطق عربي صوتي / مرادف عربي / إنجليزي / مخصص (`مفرد / جمع` أو `مفرد\جمع`) | `%APPDATA%\BambuStudio\arabic_keywords.json` |
| **RTL & التشكيل** | تفعيل/تعطيل تشكيل الحروف في ImGui واتجاه RTL في الصفحات الداخلية | `arabic_addon.ini` |
| **سجل التشخيص** | معطّل افتراضياً؛ يُفعَّل من الواجهة فقط عند الحاجة لتتبع الأعطال | `%APPDATA%\BambuStudio\arabic_hook.log` |

> **التحديث وإعادة التثبيت:** عند تحديث Bambu Studio مستقبلاً، أعد تشغيل **`Install-Arabic.bat`** فقط وستُطبَّق تلقائياً كل تفضيلاتك المحفوظة في `%APPDATA%`.
> **الإزالة الكاملة:** اضغط **إلغاء التثبيت** في المثبّت أو شغّل `Uninstall-Arabic.ps1` (أو احذف `dbgeng.dll` و `bambu_arabic.ini` ومجلد `resources\i18n\ar` إذا استخدمت النسخ المباشر).

---

## الأمان والشفافية (مهم جداً قبل التثبيت)

لأن النسخة الرسمية من **Bambu Studio** على ويندوز ترفض تحميل اللغة العربية وتفتقر خطوط العرض ثلاثي الأبعاد فيها للحروف العربية، يعتمد المشروع على مكتبة **`dbgeng.dll`** (مصدرها مفتوح بالكامل في `runtime_hook/`) لتفعيل اللغة العربية داخل الذاكرة وقت التشغيل **دون لمس `bambu-studio.exe` أو `BambuStudio.dll`** (ما يحافظ على التوقيع الرقمي الرسمي لشركة Bambu Lab).

**ماذا تفعل الإضافة وما المخاطر المحتملة؟**
- **بدون اتصال بالشبكة أو تتبع**: ملف `dbgeng.dll` لا يحتوي على أي كود شبكي، ولا يرسل أي بيانات، ويمرر نداءات النظام الأصلية إلى `System32\dbgeng.dll` فقط.
- **إشعار SmartScreen / مضاد الفيروسات**: لأن ملفات `dbgeng.dll` والسكربتات غير موقّعة رقمياً بشهادة مدفوعة، قد يعرض Windows SmartScreen أو بعض برامج الحماية تحذيراً احترازياً عند التنزيل الأول (تقنية DLL side-loading تشبه ما تستخدمه بعض برامج التصحيح).
- **التحقق والبناء الذاتي**: يتم بناء الإصدارات تلقائياً عبر GitHub Actions مع بصمات تحقق `SHA256SUMS.txt`. ولأعلى درجة أمان، يمكنك مراجعة الكود في [`runtime_hook/src/`](runtime_hook/src/) وبناء `dbgeng.dll` بنفسك عبر `runtime_hook\build.bat`.

---

## تحديث الترجمة لنسخ Bambu Studio القادمة (للمطورين)

```powershell
python tools\update_for_new_version.py
python tools\package_release.py
```

---

<details>
<summary>English Overview & Repository Structure</summary>

Full Arabic UI localization for **Bambu Studio** on Windows (tested on **Bambu Studio `02.09.02.63` and `02.09.01.70` x64**):
- **Non-destructive & ownership-aware**: Preserves signed `bambu-studio.exe` and `BambuStudio.dll`; tracks created files and versioned backups via `arabic_manifest.json`; discovers runtime hooks dynamically via `.pdata` and string XREFs and declines gracefully when targets are absent.
- **Zero dependencies for end users**: `BambuStudio-Arabic-Windows.zip` (GUI installer + Safe No-DLL fallback + font/keyword customizer), `BambuStudio-Arabic-CopyToFolder.zip`, and `BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip` (works with Smart App Control ON without modifying Windows security settings) require no Python, gettext, or VC++ Redistributable (`dbgeng.dll` imports only `KERNEL32.dll`).

| Path | Purpose |
| --- | --- |
| `Install-Arabic.bat` / `Install-Arabic.ps1` | Zero-dependency 2-tab GUI Installer, `arabic_manifest.json` recovery, Font & 48-Keyword customizer |
| `Uninstall-Arabic.ps1` | Ownership-aware clean uninstaller and version-checked backup/language restorer |
| `translations/BambuStudio_ar.po` & `.mo` | Arabic catalog (6,516 strings: 6,467 translated, 49 intentionally English tokens/units, 0 untranslated prose; 6 Arabic plural forms) |
| `translations/keywords_glossary.json` | 48 curated 3D printing terms + Phonetic Arabic, `when_en` scoping & clitic rules |
| `translations/web_text_ar.json` & `device_page_html_ar.json` | Arabic strings for Home, Wizard & Device pages |
| `assets/fonts/` | Google `NotoSansArabic-Regular.ttf` & `NotoSansArabic-Bold.ttf` (`OFL.txt`) |
| `runtime_hook/` | C++20 source + MinHook (`LICENSE.txt`) + `build.bat` + `test_arabic_runtime.cpp` |
| `tools/` | `mo_compiler.py`, `patch_web_resources.py`, `update_for_new_version.py`, `package_release.py` |
| `tests/` | Automated C++, PO/MO/patch/license, and PowerShell install/update/uninstall fixture suites |
| `upstream_patch/` | Verified C++ patch proposal (`git apply --check` clean) for `bambulab/BambuStudio` |

</details>
