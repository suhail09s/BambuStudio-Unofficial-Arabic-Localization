# التعريب غير الرسمي لبرنامج Bambu Studio

واجهة عربية شاملة (غير رسمية ومجتمعية) لبرنامج **Bambu Studio** على نظام ويندوز، مصممة لتكون **آمنة، قابلة للتخصيص، وسهلة التثبيت أو النسخ المباشر** دون أي تعديل على الملفات التنفيذية الأصلية للبرنامج.

> **تنويه:** هذا مشروع مجتمعي **غير رسمي** وغير تابع لشركة Bambu Lab.

[![بناء حزمة ويندوز](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6)](#دليل-التثبيت-المحدث)
[![بدون تعديل الملفات الأصلية](https://img.shields.io/badge/Signed%20Binaries-Preserved-00AE42)](#الأمان-والشفافية-مهم-جداً-قبل-التثبيت)
[![الترخيص](https://img.shields.io/badge/License-AGPL--3.0-blue)](LICENSE)

<details>
<summary>English Overview & Repository Structure (Click to expand)</summary>

Full Arabic UI localization and Arabic 3D Text Tool support for **Bambu Studio** (`برنامج بامبو لاب`) on Windows (tested on **Bambu Studio `02.09.02.63` and `02.09.01.70` x64**):
- **Arabic 3D Text Tool & Dear ImGui Shaping**: Full Arabic letter joining and BiDi/RTL layout inside 3D Text Tool embossing input & 3D text meshes, tooltips, and menus while keeping Windows/Unix paths, `.3mf` filenames, mixed labels (`PLA 1`), decimals, and brackets intact.
- **Native Dialog Sizing & Fonts (`UI+3D` vs. `3D`)**: Full Mode applies **Segoe UI**, **Tahoma**, or **Arial** across both ImGui and native HarmonyOS-based labels (including AMS Settings and Send Print Job) via GDI/GDI+ with a DPI-aware **12pt minimum** and concise fixed-row Send captions (`BambuStudio_full.mo`), while **Noto Sans Arabic**, extra Windows Arabic fonts, and custom `.ttf` files (`3D` scope) warn the user and fall back cleanly to `Segoe UI` on native dialogs.
- **Non-destructive & Ownership-aware**: Preserves signed `bambu-studio.exe` and `BambuStudio.dll`; tracks created files and versioned backups via `arabic_manifest.json` + WAL recovery (`Recovery-Core.ps1`), detects and cleans up verified legacy/manual localization leftovers on uninstall, offers a **Force Install** confirmation prompt if verification or backup checks fail (`-Force`), and discovers runtime hooks dynamically via `.pdata` and string XREFs across app updates.
- **Zero Dependencies & 3-Tab GUI Installer**: `BambuStudio-Arabic-Windows.zip` extracts cleanly to 3 root items (`Install-Arabic.bat`, `Uninstall-Arabic.bat`, and `data/` enclosing all internal scripts/assets) with a UAC progress bar, live visual font-by-font previews, Smart App Control preflight, 48-keyword customizer (`when_en` context scoping), **3D Text Helper** tab, Safe No-DLL fallback, `-UpdateIfChanged` update sync, and **Save diagnostic log** button (`dbgeng.dll` imports only standard Windows system DLLs: `KERNEL32.dll`, `USER32.dll`, `GDI32.dll`, `gdiplus.dll`).

| Path | Purpose |
| --- | --- |
| `Install-Arabic.bat` / `Install-Arabic.ps1` | Direct `.bat` launcher (zero VBScript dependency) + UAC progress bar, zero-dependency 3-tab GUI Installer, `-UpdateIfChanged` update sync, live font preview, 48-Keyword customizer, and 3D Text Helper |
| `Recovery-Core.ps1` / `Compatibility.ps1` / `Diagnostics.ps1` | Shared WAL recovery engine + ACL snapshots, `compatibility.json` Smart App Control & version checks, and diagnostic bundle builder |
| `Uninstall-Arabic.bat` / `Uninstall-Arabic.ps1` | One-click `.bat` launcher and ownership-aware clean uninstaller sharing `Recovery-Core.ps1` and version-checked backup/language restorer |
| `translations/BambuStudio_ar.po`, `.mo` & `BambuStudio_full.mo` | Arabic catalog (`6,516` strings: `6,467` translated, `49` intentionally English tokens/units, `0` untranslated prose; 6 Arabic plural forms) + compact Full Mode catalog |
| `translations/keywords_glossary.json`, `full_mode_compact_labels.json`, `safe_mode_fallback_sources.json` & `imgui_ascii_keys.json` | 48 curated 3D printing terms + Phonetic Arabic, `when_en` scoping, Full Mode compact labels, Safe Mode fallback policy, and ImGui key data |
| `translations/web_text_ar.json` & `device_page_html_ar.json` | Arabic strings for Home, Wizard & Device pages |
| `assets/fonts/` | Google `NotoSansArabic-Regular.ttf` & `NotoSansArabic-Bold.ttf` (`OFL.txt`) |
| `runtime_hook/` | C++20 source (`native_fonts`, ImGui shaping, RTL/BiDi, HMS backup) + MinHook (`LICENSE.txt`) + `build.bat` + `test_arabic_runtime.cpp` |
| `tools/` | `mo_compiler.py`, `patch_web_resources.py`, `build_full_mode_catalog.py`, `sync_recovery_core.py`, `update_compatibility_docs.py`, `update_for_new_version.py`, `package_release.py` |
| `tests/` & `docs/` | Automated C++, PO/MO/patch/license, PowerShell install/update/recovery/progress fixture suites, `docs/TESTING.md`, and `docs/acceptance/` 3MF fixtures |
| `upstream_patch/` | Verified C++ patch proposal (`git apply --check` clean) for `bambulab/BambuStudio` |

</details>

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
- **قراءة أوضح للخطوط، نوافذ متوازنة (12pt كحد أدنى)، ومعاينة بصرية حية**:
  - ضبط **`Segoe UI` بحجم `110%`** كخيار افتراضي، مع مقاسات مرنة من **`75%` إلى `160%`** وحدٍّ أدنى مريح (`12pt`) للنوافذ الأصلية وتكييف مساحة أزرار الإرسال، مع دعم **`Tahoma`** و**`Arial`** (كخطوط معتمدة لكامل البرنامج ونوافذ النظام و3D)، إضافةً إلى **`Noto Sans Arabic`** واكتشاف خطوط ويندوز العربية واختيار ملف `.ttf` مخصص مع معاينة بصرية لكل خط وتنبيه تلقائي بأن الخطوط غير المعتمدة قد لا تعمل بشكل كامل في جميع النوافذ.
- **أداة «محضّر النص ثلاثي الأبعاد» المدمجة (تبويب مستقل)**:
  - تبويب مخصص لتحويل وربط النص العربي (مع عكس الاتجاه البصري اختياريًا والاحتفاظ بالتشكيل أو إزالته) لنسخه مباشرةً إلى أداة النص ثلاثي الأبعاد في **الوضع الآمن (بدون DLL)** أو في أي تطبيق لا يدعم تشكيل العربية.
- **واجهة تثبيت منظّمة وتشغيل متوافق مع كل إصدارات ويندوز**:
  - عند فك ضغط الحزمة الرئيسية تجد 3 عناصر واضحة فقط: **`Install-Arabic.bat`** للتثبيت، و**`Uninstall-Arabic.bat`** للإزالة، ومجلد **`data\`** الذي يجمع بقية الملفات الداخلية دون إرباك، مع شريط تقدّم لعملية التثبيت تحت صلاحيات المسؤول (UAC)، وسجل استعادة تعاملي (WAL) مع حفظ صلاحيات المجلد (ACL).
- **متوافق مع Smart App Control وفحص استباقي ذكي (الوضع الآمن بدون DLL)**:
  - فحص استباقي لحالة Smart App Control في ويندوز 11 قبل التثبيت للتنبيه المسبق وتجنّب خطأ `0xc0e90002`، مع إتاحة الوضع الآمن `SafeNoDLL` لتعريب القوائم والويب وأكواد الأخطاء دون تعطيل حماية النظام ودون ظهور رموز `????`.
- **نسخة البرنامج المختبرة وتوافق آمن**:
  - مُختبر على **Bambu Studio `02.09.02.63` و `02.09.01.70` (Windows x64)** مع آلية اكتشاف ديناميكية ترفض تفعيل الخطافات بأمان إذا اختلفت بنية الإصدار.
- **متوافق مع التحديثات المستقبلية ومجاني بالكامل**:
  - بدون أي متطلبات برمجية مسبقة، ويكتشف المثبّت تغيّر `BambuStudio.dll` بعد تحديث البرنامج لينبّهك فورًا أو يعيد تطبيق تفضيلاتك المحفوظة في `%APPDATA%` آليًا عبر الخيار `-UpdateIfChanged` مع سجل ملكية `arabic_manifest.json` ونسخ احتياطية واعية بالإصدار.

---

## لقطات شاشة

### دعم كتابة وتجسيم النصوص العربية داخل برنامج بامبو لاب (3D Text Tool)
![دعم كتابة النصوص العربية ثلاثية الأبعاد — برنامج بامبو لاب](docs/screenshots/arabic-3d-text-label.png)

### واجهة Bambu Studio باللغة العربية
![واجهة Bambu Studio العربية](docs/screenshots/bambu-arabic-ui.png)

### المثبّت بنقرة واحدة — معاينة الخطوط الحية وفحص التوافق (`Segoe UI 110%`)
![تبويب التثبيت والخطوط](docs/screenshots/installer-fonts.png)

### تخصيص مصطلحات الطباعة (الافتراضي، مرادفات عربية، نطق صوتي، ومخصص)
![تبويب مصطلحات الطباعة](docs/screenshots/installer-keywords.png)

### محضّر النص ثلاثي الأبعاد — تشكيل النصوص ونسخها لأداة 3D Text
![تبويب محضّر النص ثلاثي الأبعاد](docs/screenshots/installer-text-helper.png)

---

### زر حفظ سجل التشخيص
يتيح زر **حفظ سجل التشخيص** داخل المثبّت تصدير نسخة من ملف `%APPDATA%\BambuStudio\arabic_hook.log` إلى المسار الذي تختاره دون تعديل السجل الأصلي. يتطلب إنشاء هذا السجل تفعيل خيار **تفعيل ملف سجل التشخيص** في الوضع الكامل، ثم حفظ التفضيلات وإعادة تشغيل **Bambu Studio** وتكرار الخطوة المراد فحصها *(لا ينشئ الوضع الآمن ملف `arabic_hook.log`)*.

---

## دليل التثبيت المحدث

> [!TIP]
> **التحميل السريع — المثبّت الرئيسي (مُوصى به لمعظم المستخدمين):**
> 📥 **[تحميل `BambuStudio-Arabic-Windows.zip` مباشرةً (أحدث إصدار)](https://github.com/suhail09s/BambuStudio-Unofficial-Arabic-Localization/releases/latest/download/BambuStudio-Arabic-Windows.zip)**
> يحتوي عند فك الضغط على **`Install-Arabic.bat`** و**`Uninstall-Arabic.bat`** ومجلد **`data\`** المنظّم، ويشمل المثبّت الرسومي الكامل ومعاينة الخطوط الحية وتخصيص المصطلحات والوضع الآمن بدون DLL ومحضّر النص ثلاثي الأبعاد. *(للمزيد من الحزم راجع [صفحة الإصدارات (Releases)](https://github.com/suhail09s/BambuStudio-Unofficial-Arabic-Localization/releases/latest)).*

### أولًا: تحضير سريع قبل البدء
1. تأكد من إغلاق **برنامج بامبو لاب (`Bambu Studio`)** تماماً (تحقق أيضًا من أيقونة شريط المهام بجانب الساعة).
2. حمّل حزمة المثبّت الرئيسية **[`BambuStudio-Arabic-Windows.zip`](https://github.com/suhail09s/BambuStudio-Unofficial-Arabic-Localization/releases/latest/download/BambuStudio-Arabic-Windows.zip)** *(أو اختر حزمة النسخ اليدوي من [صفحة الإصدارات](https://github.com/suhail09s/BambuStudio-Unofficial-Arabic-Localization/releases/latest))*.
3. **مهم جداً — فك الضغط أولًا:** انقر بزر الفأرة الأيمن على ملف `.zip` ← اختر **Extract All / استخراج الكل** إلى مجلد عادي قبل تشغيل أي ملف. *(إذا ظهرت علامة حظر من الإنترنت، افتح خصائص ملف الـ ZIP وضع علامة على **Unblock / إلغاء الحظر** قبل الاستخراج).*

---

### الطريقة الأولى: المثبّت الرسومي بنقرة واحدة — الحزمة الرئيسية (مُوصى به)
1. فك ضغط **[`BambuStudio-Arabic-Windows.zip`](https://github.com/suhail09s/BambuStudio-Unofficial-Arabic-Localization/releases/latest/download/BambuStudio-Arabic-Windows.zip)** بالكامل إلى مجلد عادي (ستجد بداخله `Install-Arabic.bat` و`Uninstall-Arabic.bat` ومجلد `data`).
2. انقر نقرًا مزدوجًا على **`Install-Arabic.bat`** لتشغيل المثبّت مباشرةً.
   - *(إن ظهرت نافذة حماية Windows SmartScreen: اضغط **مزيد من المعلومات ← تشغيل على أي حال**).*
3. تأكد من مجلد **Bambu Studio** المكتشف تلقائيًا (`C:\Program Files\Bambu Studio`)، واختر الخط والحجم المناسبين (`Segoe UI 110%` افتراضيًا).
   - *(إذا كان جهازك يفعّل Smart App Control وظهرت سابقًا رسالة خطأ `0xc0e90002`، فعّل خيار **«الوضع الآمن بدون مكتبة `dbgeng.dll`»**).*
4. *(اختياري)* من تبويب **مصطلحات الطباعة (48)** يمكنك تغيير أي مصطلح بين العربي الافتراضي أو النطق الصوتي أو الإنجليزية أو نص مخصص.
5. اضغط **تثبيت / تحديث التعريب** ووافق على نافذة الصلاحيات (UAC)، ثم شغّل **Bambu Studio**.

---

### خط وحجم الوضع الكامل

يشمل إعداد الخط والحجم في **الوضع الكامل** نصوص واجهة العرض ثلاثي الأبعاد (ImGui) ونصوص نوافذ ويندوز الأصلية (بما فيها نوافذ **إعدادات AMS** و**نافذة إرسال الطباعة**) عبر واجهتَي GDI وGDI+، مع حدٍّ أدنى افتراضي قدره **12 نقطة** مراعٍ لكثافة الشاشة (DPI) مع الحفاظ على أنماط الخط (عريض/مائل/تسطير) وقياس النص ورسمه بنفس الخط دون تعديل ملفات الخطوط الأصلية للبرنامج أو هندسة مجسمات النص ثلاثية الأبعاد.

- تستخدم النوافذ الأصلية الخطوط المثبّتة المعتمدة (**`Segoe UI`** أو **`Tahoma`** أو **`Arial`**) لكامل البرنامج والنوافذ و3D (`UI+3D`).
- أما خط **`Noto Sans Arabic`** وخطوط العربية الإضافية في ويندوز وملفات `.ttf` المخصصة (`[3D]`) فتُطبَّق على واجهة العرض ثلاثي الأبعاد، بينما تستخدم النوافذ الأصلية خط **`Segoe UI`** لتفادي اقتصاص الأسطر ذات الارتفاع الثابت أو مشكلات تحرير الخطوط المؤقتة؛ ويعرض لك المثبّت تنبيهًا يتيح المتابعة أو الرجوع إلى `Segoe UI`. *(تبقى خطوط الأيقونات وجلسات اللغات غير العربية والوضع الآمن كما هي دون تغيير).*
- في الصفَّين ذوَي المساحة المحدودة داخل نافذة الإرسال، يعتمد الوضع الكامل عنوانَين موجزَين هما **تسوية السطح** و**ألوان خارجية** مع الإبقاء على نص التلميح التفصيلي بالكامل لتجنب تصغير بقية النصوص العربية.
- **خيارات متقدمة عبر `%APPDATA%\BambuStudio\arabic_addon.ini`:** يمكن إضافة `native_fonts=0` لتعطيل تعديل خطوط النوافذ الأصلية فقط، أو ضبط `native_min_points` بين `9` و`18` (الافتراضي `12`). تبقى هذه القيم محفوظة عند حفظ التفضيلات وتُفعَّل بعد إعادة تشغيل Bambu Studio.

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

- **بعد تحديث Bambu Studio لإصدار أحدث:** أعد تشغيل **`Install-Arabic.bat`** واضغط **تثبيت / تحديث التعريب**؛ أو شغّل `Install-Arabic.bat -Silent -UpdateIfChanged` لإعادة تطبيق تفضيلاتك المحفوظة تلقائيًا وتحديث النسخ الاحتياطية الخاصة بالإصدار الجديد عند تغيّر `BambuStudio.dll`.
- **الإزالة الكاملة واسترجاع اللغة الأصلية:** اضغط **إلغاء التثبيت** داخل المثبّت أو شغّل **`Uninstall-Arabic.bat`** (سيزيل ملفات الإضافة وبقايا التعريب القديمة أو اليدوية المكتشفة ويستعيد النسخ الاحتياطية وإعداد اللغة السابق).
- **تعارض النسخ الاحتياطي أو بقايا تعريب قديم عند التثبيت:** إذا فشل التحقق من النسخ الاحتياطية أو وُجد سجل تالف من تثبيت أقدم، سيعرض لك المثبّت نافذة تأكيد تتيح **فرض تثبيت التعريب** وتجاوز السجلات المتعارضة تلقائيًا.
- **خطأ `'exist' is not recognized` عند تشغيل `Install-Arabic.bat`:** يعني أن الملف شُغّل مباشرةً من داخل عارض الـ ZIP دون استخراج؛ فك الضغط عن جميع الملفات إلى مجلد عادي أولًا ثم أعد التشغيل.
- **خطأ `dbgeng.dll ... Error status 0xc0e90002`:** حماية **Smart App Control** في ويندوز 11 تمنع مكتبة غير موقّعة تجاريًا؛ شغّل **`Install-Arabic.bat`** وفعّل **«الوضع الآمن بدون مكتبة `dbgeng.dll`»** دون تعطيل أمان النظام.

---

### التثبيت الصامت والأتمتة عبر سطر الأوامر

للمستخدمين المتقدمين أو للأتمتة بعد تحديث البرنامج:
- **تثبيت صامت:** `Install-Arabic.bat -Silent ...` أو `powershell -File data\Install-Arabic.ps1 -Silent ...`
- **مزامنة تلقائية بعد تحديث Bambu Studio:** أضف الخيار `-UpdateIfChanged` لإعادة تطبيق تفضيلاتك المحفوظة تلقائيًا عند تغيّر `BambuStudio.dll` فقط.
- **تشغيل المثبّت الرسومي مباشرةً عبر PowerShell:**
  ```powershell
  powershell -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File .\data\Install-Arabic.ps1
  ```

---

## أداة محضّر النص ثلاثي الأبعاد (ميزة مستقلة)

تبويب مستقل داخل المثبّت (لا يتطلب إعادة التثبيت) يساعدك على تجهيز النصوص العربية قبل لصقها في أداة النص ثلاثي الأبعاد (`3D Text`) أو أي برنامج آخر لا يدعم ربط الحروف العربية:
- اكتب النص العربي ليُحوَّل تلقائيًا إلى نص متصل الحروف ومضبوط الاتجاه (مع خيار عكس الاتجاه البصري والاحتفاظ بالتشكيل أو إزالته).
- انسخ الناتج بضغطة زر والصقه مباشرةً داخل **برنامج بامبو لاب** *(مفيد خصوصًا عند استخدام الوضع الآمن بدون `dbgeng.dll`)*.

---

### لغة النصوص في الوضع الآمن

في **الوضع الآمن (عبر خانة `Türkçe`) فقط** وبدون مكتبة DLL، لا يستطيع خط ImGui الأصلي عرض العربية وربط حروفها في بعض الأجزاء؛ لذلك تبقى **تلميحات شريط الأدوات أعلى المشهد، ورسائل تقدم التقطيع، ونصائح Daily Tips، ونصوص المشهد غير المدعومة بالإنجليزية** بدلًا من `???`. تظل القوائم الأصلية وصفحات الويب الداعمة للعربية معرّبة، وقد يظهر مصطلح إنجليزي في قائمة إذا شاركت نفس مفتاح الترجمة مع ImGui، كما تبقى أسماء النماذج التي يدخلها المستخدم أو النصوص الواردة عبر الشبكة غير مترجمة. *(أما الوضع الكامل وملف الترجمة الكامل ومكتبة `dbgeng.dll` فلا تتأثر بهذه السياسة).*

---

## خيارات التخصيص وملفات الإعدادات

| الخيار | التفاصيل | مسار الحفظ |
| --- | --- | --- |
| **الخط والحجم (النوافذ و3D)** | خطوط معتمدة لكامل البرنامج (`Segoe UI` افتراضي `110%`، `Tahoma`، `Arial`) أو خطوط للعرض ثلاثي الأبعاد `[3D]` فقط (`Noto Sans Arabic`، خطوط العربية في ويندوز، أو `.ttf` مخصص مع معاينة بصرية وتنبيه توافق للنوافذ الأصلية) بمقياس `75%`–`160%` | `%APPDATA%\BambuStudio\arabic_addon.ini` |
| **مصطلحات الطباعة (48)** | افتراضي / نطق عربي صوتي / مرادف عربي / إنجليزي / مخصص (`مفرد / جمع` أو `مفرد\جمع`) | `%APPDATA%\BambuStudio\arabic_keywords.json` |
| **محضّر النص ثلاثي الأبعاد** | تبويب مستقل لتشكيل النص العربي وعكس اتجاهه بصريًا ونسخه مباشرةً إلى أداة `3D Text` (مفيد في الوضع الآمن بدون DLL) | يُنسخ إلى الحافظة |
| **RTL & التشكيل** | تفعيل/تعطيل ربط الحروف العربية في ImGui واتجاه RTL في الصفحات الداخلية | `arabic_addon.ini` |
| **سجل التشخيص** | معطّل افتراضياً؛ يُفعَّل من الواجهة فقط عند الحاجة لتتبع الأعطال، ويُصدَّر عبر زر **حفظ سجل التشخيص** | `%APPDATA%\BambuStudio\arabic_hook.log` |

---

## الأمان والشفافية (مهم جداً قبل التثبيت)

لأن النسخة الرسمية من **Bambu Studio** على ويندوز ترفض تحميل اللغة العربية وتفتقر خطوط العرض ثلاثي الأبعاد فيها للحروف العربية، يعتمد المشروع على مكتبة **`dbgeng.dll`** (مصدرها مفتوح بالكامل في [`runtime_hook/src/`](runtime_hook/src/)) لتفعيل اللغة العربية داخل الذاكرة وقت التشغيل **دون لمس `bambu-studio.exe` أو `BambuStudio.dll`** (ما يحافظ على التوقيع الرقمي الرسمي لشركة Bambu Lab).

- **بدون اتصال بالشبكة أو تتبع**: مكتبة `dbgeng.dll` لا تحتوي على أي كود شبكي، ولا ترسل أي بيانات، وتمرر نداءات النظام الأصلية إلى `System32\dbgeng.dll` فقط. (راجع [SECURITY.md](SECURITY.md) و[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)).
- **إشعار SmartScreen / مضاد الفيروسات**: لأن ملفات `dbgeng.dll` والسكربتات غير موقّعة بشهادة تجارية مدفوعة، قد يعرض Windows SmartScreen أو بعض برامج الحماية تحذيراً احترازياً عند التنزيل الأول.
- **التحقق والبناء الذاتي**: تُبنى حزم الإصدارات تلقائياً عبر GitHub Actions مع بصمات تحقق `SHA256SUMS.txt`، ويمكنك فحص الشيفرة وبناء `dbgeng.dll` محلياً عبر `runtime_hook\build.bat`.

---

## الاسترداد الآمن، التشخيص، واختبار القبول

- **تعافٍ تلقائي من الانقطاع:** يسجّل المثبّت خطواته مسبقًا قبل تعديل الملفات ويستعيد الحالة السابقة تلقائيًا عند الفشل أو التشغيل التالي؛ لا تحذف ملف `.arabic-transaction.json` أو مجلدات `.arabic-recovery-*` يدويًا أثناء معالجة أي عطل.
- **نسخ احتياطية موثوقة ومراقبة السلامة:** لا تُستعاد نسخة احتياطية تغيّرت بصمتها، وتبقى الملفات المعدّلة للمراجعة دون حذف عشوائي، كما يحفظ المثبّت ملف حالة محلي مختصر يحتوي على قدرات التشغيل وهوية الملفات فقط دون أي نصوص مشاريع أو بيانات حساب.
- **زر حفظ سجل التشخيص:** يتيح تصدير نسخة من ملف `arabic_hook.log` (إن وُجد) إلى الموقع الذي تختاره عند الحاجة للدعم أو المراجعة.
- **مشروع اختبار القبول:** يحتوي ملف [`Arabic-3D-Text-Acceptance.3mf`](docs/acceptance/Arabic-3D-Text-Acceptance.3mf) على ثماني حالات نصية قابلة للتحرير مع مجسمات مرجعية مستقلة؛ اتبع دليل [`ACCEPTANCE.md`](docs/acceptance/ACCEPTANCE.md) لاختبار الكتابة والمؤشر والتراجع والحفظ وإعادة الفتح والتصدير، وراجع [دليل اختبارات المطورين](docs/TESTING.md) للفحوص التلقائية. *(لا توفّر حزم النسخ اليدوي المباشر ضمانات السجل التفاعلي والنسخ الاحتياطي الخاصة بالمثبّت).*

---

## تحديث الترجمة لنسخ Bambu Studio القادمة (للمطورين)

```powershell
python tools\update_for_new_version.py
python tools\package_release.py
```

---

<!-- BEGIN_COMPATIBILITY -->
## توافق إصدارات Bambu Studio

- **آخر إصدار مختبَر من Bambu Studio:** `02.09.02.63` (Windows x64).
- **الإصدارات المختبَرة المسجّلة:** `02.09.01.70`, `02.09.02.62`, `02.09.02.63`.
- يعرض المثبّت الإصدار المثبّت على جهازك بجانب آخر إصدار مختبَر، وتُوسَم الإصدارات الأحدث أو غير المدرجة بأنها **غير مختبَرة** (ولا يعني ذلك عدم عملها؛ إذ تستمر الترجمة بالعمل وتبقى النصوص الجديدة بالإنجليزية لحين تحديث الترجمة).
- **حالة التحقق (`2026-12-06`):** تم اعتماد التوافق لإصدار `02.09.02.63` على `Windows x64`.
- **مصدر بيانات التوافق:** [`compatibility.json`](compatibility.json) (اكتشاف الإصدار المثبّت لا يعدّل قائمة الإصدارات المختبَرة تلقائيًا).
<!-- END_COMPATIBILITY -->
