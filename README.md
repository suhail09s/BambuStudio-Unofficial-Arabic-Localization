# التعريب غير الرسمي لبرنامج Bambu Studio — Unofficial Arabic Localization

واجهة عربية شاملة (غير رسمية ومجتمعية) لبرنامج **Bambu Studio** على نظام ويندوز، مصممة لتكون **آمنة، قابلة للتخصيص، وسهلة التثبيت أو النسخ المباشر** دون أي تعديل على الملفات التنفيذية الأصلية للبرنامج.

> **تنويه:** هذا مشروع مجتمعي **غير رسمي** وغير تابع لشركة Bambu Lab.

[![بناء حزمة ويندوز](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6)](#دليل-التثبيت-المحدث)
[![بدون تعديل الملفات الأصلية](https://img.shields.io/badge/Signed%20Binaries-Preserved-00AE42)](#الأمان-والشفافية-مهم-جداً-قبل-التثبيت)
[![الترخيص](https://img.shields.io/badge/License-AGPL--3.0-blue)](LICENSE)

---

## المميزات الرئيسية

- **دعم كتابة وتجسيم النصوص العربية داخل برنامج بامبو لاب (3D Text Tool)**:
  - يمكنك الآن كتابة النصوص العربية مباشرةً داخل أداة النص ثلاثي الأبعاد في **برنامج بامبو لاب** مع اتصال الحروف العربية واتجاهها الصحيح من اليمين إلى اليسار (BiDi + RTL) سواءً في صندوق الإدخال أو على المجسم ثلاثي الأبعاد القابل للطباعة نفسه.
- **دعم العربية داخل واجهة العرض ثلاثي الأبعاد (Dear ImGui)**:
  - تشكيل وربط الحروف العربية في التلميحات والقوائم المنسدلة والتنبيهات، مع حماية تماسك النصوص المختلطة مثل مسارات الملفات وامتداداتها (`.3mf`)، وتسميات المواد (`PLA 1`)، والأرقام العشرية، والنسب المئوية.
- **تغطية شاملة لواجهة البرنامج (`6,516` سلسلة نصية)**:
  - تشمل القوائم الرئيسية، التفضيلات، شريط العمليات، نوافذ الطابعة وأكواد الأخطاء (HMS)، وصفحة البداية والأجهزة (`6,467` سلسلة مترجمة، و`49` رموز ووحدات واختصارات لوحة مفاتيح مُبقاة بالإنجليزية عمداً، مع `0` نصوص شرح غير مترجمة، وصيغ الجمع العربية الست).
- **تخصيص 48 مصطلح طباعة + النطق الصوتي ومنع تعارض المعاني**:
  - تحسينات افتراضية أدق مثل اعتماد **`القطعة / القطع`** (بدلًا من «كائن / كائنات» مع ضبط التأنيث وصيغ الجمع) واعتماد **`العرض`** في خيار `Boldness` بأداة النص ثلاثي الأبعاد.
  - تخصيص 48 مصطلحًا تشمل أيضًا: **الجزء/الأجزاء**، **اللوح/الألواح**، **المعدِّل**، **الشبكة**، **السُمك**، **الخلوص**، **التفاوت**، **الحركة السريعة/التنقل**، **قدم الفيل**، **المحيط**، وغيرها — مع الاختيار بين الافتراضي، أو **النطق الصوتي العربي** (مثل `سيم`، `إكسترودر`، `فيلامنت`، `نوزل`، `أوبجكت`)، أو المرادفات العربية، أو الإنجليزية، أو كتابة **مصطلح مخصص (`مفرد / جمع`)** مع قواعد نطاق سياقية (`when_en`) تمنع تداخل الكلمات المتشابهة.
- **قراءة أوضح للخطوط**:
  - ضبط **`Segoe UI` بحجم `110%`** كخيار افتراضي، مع مقاسات مرنة من **`75%` إلى `160%`** أو اختيار خط مخصص (`Noto Sans Arabic` أو `Tahoma` أو `Arial` أو أي ملف `.ttf`).
- **متوافق مع Smart App Control (الوضع الآمن بدون DLL)**:
  - في حال تفعيل حماية Windows 11 Smart App Control التي تمنع ملفات DLL غير الموقّعة تجاريًا (`0xc0e90002`)، يتيح المثبّت أو حزمة `SafeNoDLL` تعريب القوائم والويب وأكواد الأخطاء دون تعطيل حماية النظام ودون ظهور رموز `????`.
- **نسخة البرنامج المختبرة وتوافق آمن**:
  - مُختبر على **Bambu Studio `02.09.02.63` و `02.09.01.70` (Windows x64)** مع آلية اكتشاف ديناميكية ترفض تفعيل الخطافات بأمان إذا اختلفت بنية الإصدار.
- **متوافق مع التحديثات المستقبلية ومجاني بالكامل**:
  - بدون أي متطلبات برمجية مسبقة (لا يحتاج Python أو أدوات تطوير على جهاز المستخدم)، ويحفظ تفضيلاتك في `%APPDATA%` مع سجل ملكية `arabic_manifest.json` ونسخ احتياطية واعية بالإصدار لاسترجاع نظيف.

---

## لقطات شاشة

### دعم كتابة وتجسيم النصوص العربية داخل برنامج بامبو لاب (3D Text Tool)
![دعم كتابة النصوص العربية ثلاثية الأبعاد — برنامج بامبو لاب](docs/screenshots/arabic-3d-text-label.png)

### واجهة Bambu Studio باللغة العربية
![واجهة Bambu Studio العربية](docs/screenshots/bambu-arabic-ui.png)

### المثبّت بنقرة واحدة — اختيار الخطوط والحجم (`Segoe UI 110%`)
![تبويب التثبيت والخطوط](docs/screenshots/installer-fonts.png)

### تخصيص مصطلحات الطباعة (الافتراضي، مرادفات عربية، نطق صوتي، ومخصص)
![تبويب مصطلحات الطباعة](docs/screenshots/installer-keywords.png)

---

## دليل التثبيت المحدث

### أولًا: تحضير سريع قبل البدء
1. تأكد من إغلاق **برنامج بامبو لاب (`Bambu Studio`)** تماماً (تحقق أيضًا من أيقونة شريط المهام بجانب الساعة).
2. حمّل الحزمة المناسبة من صفحة [الإصدارات (Releases)](../../releases).
3. **مهم جداً — فك الضغط أولًا:** انقر بزر الفأرة الأيمن على ملف `.zip` ← اختر **Extract All / استخراج الكل** إلى مجلد عادي قبل تشغيل أي ملف. *(إذا ظهرت علامة حظر من الإنترنت، افتح خصائص ملف الـ ZIP وضع علامة على **Unblock / إلغاء الحظر** قبل الاستخراج).*

---

### الطريقة الأولى: المثبّت الرسومي بنقرة واحدة (مُوصى به)
1. استخرج ملف **`BambuStudio-Arabic-Windows.zip`** بالكامل داخل مجلد مستقل.
2. شغّل **`Install-Arabic.bat`** بالنقر المزدوج.
   - *(إن ظهرت نافذة Windows SmartScreen: اضغط **More info / مزيد من المعلومات** ← **Run anyway / تشغيل على أي حال**).*
3. من تبويب **التثبيت والخطوط**:
   - تأكد من مسار تثبيت **Bambu Studio** (يُكتشف تلقائيًا في `C:\Program Files\Bambu Studio`).
   - اختر الخط العربي وحجمه (`75%`–`160%`، والافتراضي `Segoe UI 110%`).
   - فعّل أو عطّل خيار **تفعيل ربط الحروف العربية واتجاه النص في واجهة العرض ثلاثي الأبعاد** واتجاه **RTL** في الصفحة الرئيسية وصفحة الجهاز.
   - إذا كان جهازك يفعّل **Smart App Control** وظهرت سابقًا رسالة خطأ `0xc0e90002`، فعّل خيار **«الوضع الآمن بدون مكتبة `dbgeng.dll`»**.
4. من تبويب **مصطلحات الطباعة (48)** *(اختياري)*:
   - ابحث عن أي مصطلح وعدّله بين الافتراضي أو **النطق العربي الصوتي** أو مرادف عربي أو الإنجليزية أو نص مخصص (`مفرد / جمع`)، أو استخدم أزرار التبديل الجماعي.
5. اضغط **تثبيت / تحديث التعريب** ووافق على نافذة صلاحيات المسؤول (UAC)، ثم شغّل **Bambu Studio**.

---

### الطريقة الثانية: النسخ المباشر بدون مثبّت (نسخ ولصق في المجلد)
لمن يفضّل النسخ اليدوي دون تشغيل سكربتات `.bat` / PowerShell:

| الحزمة | ما تشمله | متى تستخدمها؟ |
| --- | --- | --- |
| **`BambuStudio-Arabic-CopyToFolder.zip`** | التعريب الكامل (القوائم + الويب + العرض ثلاثي الأبعاد + كتابة النصوص العربية 3D) | لمعظم أجهزة Windows 10 / 11 (عند عدم حظر DLL غير الموقّع) |
| **`BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip`** | تعريب القوائم والويب وأكواد HMS عبر لغة `Türkçe` بدون `dbgeng.dll` | عندما يكون **Smart App Control** مفعّلًا أو لتفادي تحذيرات DLL |

1. أغلق **Bambu Studio** تماماً.
2. **تنبيه مهم عند الانتقال من الحزمة الكاملة إلى `SafeNoDLL`:** لصق ملفات `SafeNoDLL` لا يحذف `dbgeng.dll` القديم تلقائيًا؛ **احذف `dbgeng.dll` يدويًا** من مجلد البرنامج أولًا. كما أن النسخ اليدوي يستبدل ملفات التركية (`tr`) دون إنشاء نسخ احتياطية *(للنسخ الاحتياطي والاسترجاع النظيف التلقائي يُنصح باستخدام الطريقة الأولى)*.
3. انسخ محتويات المجلد المستخرج والصقها داخل مجلد تثبيت البرنامج (عادةً `C:\Program Files\Bambu Studio\`) ووافق على الاستبدال.
4. افتح **Bambu Studio** ← **Preferences (التفضيلات)** ← **Language (اللغة)** ← اختر **العربية** (أو **Türkçe** لنسخة `SafeNoDLL`) ثم أعد تشغيل البرنامج.

---

### التحديث، الإزالة، وحل المشكلات الشائعة

- **بعد تحديث Bambu Studio لإصدار أحدث:** أعد تشغيل **`Install-Arabic.bat`** واضغط **تثبيت / تحديث التعريب**؛ سيُعاد تطبيق الخطوط والمصطلحات المحفوظة تلقائيًا مع تحديث النسخ الاحتياطية الخاصة بالإصدار الجديد.
- **الإزالة الكاملة واسترجاع اللغة الأصلية:** اضغط **إلغاء التثبيت** داخل المثبّت أو شغّل **`Uninstall-Arabic.ps1`** (سيزيل فقط الملفات المملوكة للإضافة ويستعيد النسخ الاحتياطية وإعداد اللغة السابق).
- **خطأ `'exist' is not recognized` عند تشغيل `Install-Arabic.bat`:** يعني أن الملف شُغّل مباشرةً من داخل عارض الـ ZIP دون استخراج؛ فك الضغط عن جميع الملفات إلى مجلد عادي أولًا ثم أعد التشغيل.
- **خطأ `dbgeng.dll ... Error status 0xc0e90002`:** حماية **Smart App Control** في ويندوز 11 تمنع مكتبة غير موقّعة تجاريًا؛ شغّل `Install-Arabic.bat` وفعّل **«الوضع الآمن بدون مكتبة `dbgeng.dll`»** دون تعطيل أمان النظام.

---

## خيارات التخصيص وملفات الإعدادات

| الخيار | التفاصيل | مسار الحفظ |
| --- | --- | --- |
| **الخط والحجم (3D)** | `Segoe UI` (`110%` افتراضي)، `Noto Sans Arabic`، `Tahoma`، `Arial`، أو أي `.ttf` بمقياس `75%`–`160%` | `%APPDATA%\BambuStudio\arabic_addon.ini` |
| **مصطلحات الطباعة (48)** | افتراضي / نطق عربي صوتي / مرادف عربي / إنجليزي / مخصص (`مفرد / جمع` أو `مفرد\جمع`) | `%APPDATA%\BambuStudio\arabic_keywords.json` |
| **RTL & التشكيل** | تفعيل/تعطيل ربط الحروف العربية في ImGui واتجاه RTL في الصفحات الداخلية | `arabic_addon.ini` |
| **سجل التشخيص** | معطّل افتراضياً؛ يُفعَّل من الواجهة فقط عند الحاجة لتتبع الأعطال | `%APPDATA%\BambuStudio\arabic_hook.log` |

---

## الأمان والشفافية (مهم جداً قبل التثبيت)

لأن النسخة الرسمية من **Bambu Studio** على ويندوز ترفض تحميل اللغة العربية وتفتقر خطوط العرض ثلاثي الأبعاد فيها للحروف العربية، يعتمد المشروع على مكتبة **`dbgeng.dll`** (مصدرها مفتوح بالكامل في [`runtime_hook/src/`](runtime_hook/src/)) لتفعيل اللغة العربية داخل الذاكرة وقت التشغيل **دون لمس `bambu-studio.exe` أو `BambuStudio.dll`** (ما يحافظ على التوقيع الرقمي الرسمي لشركة Bambu Lab).

- **بدون اتصال بالشبكة أو تتبع**: مكتبة `dbgeng.dll` لا تحتوي على أي كود شبكي، ولا ترسل أي بيانات، وتمرر نداءات النظام الأصلية إلى `System32\dbgeng.dll` فقط. (راجع [SECURITY.md](SECURITY.md) و[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)).
- **إشعار SmartScreen / مضاد الفيروسات**: لأن ملفات `dbgeng.dll` والسكربتات غير موقّعة بشهادة تجارية مدفوعة، قد يعرض Windows SmartScreen أو بعض برامج الحماية تحذيراً احترازياً عند التنزيل الأول.
- **التحقق والبناء الذاتي**: تُبنى حزم الإصدارات تلقائياً عبر GitHub Actions مع بصمات تحقق `SHA256SUMS.txt`، ويمكنك فحص الشيفرة وبناء `dbgeng.dll` محلياً عبر `runtime_hook\build.bat`.

---

## تحديث الترجمة لنسخ Bambu Studio القادمة (للمطورين)

```powershell
python tools\update_for_new_version.py
python tools\package_release.py
```

---

<details>
<summary>English Overview & Repository Structure</summary>

Full Arabic UI localization and Arabic 3D Text Tool support for **Bambu Studio** (`برنامج بامبو لاب`) on Windows (tested on **Bambu Studio `02.09.02.63` and `02.09.01.70` x64**):
- **Arabic 3D Text Tool & Dear ImGui Shaping**: Full Arabic letter joining and BiDi/RTL layout inside 3D Text Tool embossing input & 3D text meshes, tooltips, and menus while keeping Windows/Unix paths, `.3mf` filenames, mixed labels (`PLA 1`), decimals, and brackets intact.
- **Non-destructive & ownership-aware**: Preserves signed `bambu-studio.exe` and `BambuStudio.dll`; tracks created files and versioned backups via `arabic_manifest.json`; discovers runtime hooks dynamically via `.pdata` and string XREFs and declines gracefully when targets are absent.
- **Zero dependencies & future-update compatible**: `BambuStudio-Arabic-Windows.zip` (GUI installer + Safe No-DLL fallback + font and 48-keyword customizer with `when_en` context scoping), `BambuStudio-Arabic-CopyToFolder.zip`, and `BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip` require no Python, gettext, or VC++ Redistributable (`dbgeng.dll` imports only `KERNEL32.dll`).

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
| `tests/` | Automated C++, PO/MO/patch/license, and PowerShell install/update/uninstall/keyword fixture suites |
| `upstream_patch/` | Verified C++ patch proposal (`git apply --check` clean) for `bambulab/BambuStudio` |

</details>
