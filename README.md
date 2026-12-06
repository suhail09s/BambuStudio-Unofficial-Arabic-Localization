# التعريب غير الرسمي لبرنامج Bambu Studio — Unofficial Arabic Localization

واجهة عربية شاملة (غير رسمية ومجتمعية) لبرنامج **Bambu Studio** على نظام ويندوز، مصممة لتكون **آمنة، قابلة للتخصيص، وسهلة التثبيت أو النسخ المباشر** دون أي تعديل على الملفات التنفيذية الأصلية للبرنامج.

> **تنويه:** هذا مشروع مجتمعي **غير رسمي** وغير تابع لشركة Bambu Lab.

[![بناء حزمة ويندوز](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6)](#دليل-التثبيت-المحدث)
[![بدون تعديل الملفات الأصلية](https://img.shields.io/badge/Signed%20Binaries-Preserved-00AE42)](#الأمان-والشفافية-مهم-جداً-قبل-التثبيت)
[![الترخيص](https://img.shields.io/badge/License-AGPL--3.0-blue)](LICENSE)

---

<!-- BEGIN_COMPATIBILITY -->
## توافق إصدارات Bambu Studio / Bambu Studio compatibility

- **آخر إصدار Bambu Studio مختبر / Latest recorded tested version: `02.09.02.63` — Windows x64**.
- الإصدارات المسجلة / Recorded tested builds: `02.09.01.70`, `02.09.02.62`, `02.09.02.63`.
- يكشف المثبّت إصدار البرنامج من مجلد التثبيت المحدد ويقارنه بهذه القائمة؛ إصدار أحدث أو غير مسجل لا يُعد مختبرًا تلقائيًا.
- The installer displays the installed version beside the latest tested version. Newer or unlisted builds are marked **untested**, not automatically supported.
- هذه التغييرات المحلية تحتاج اختبار قبولك قبل النشر. / This local revision awaits your manual acceptance tests before publishing.
- مصدر المعلومات / Source of truth: [`compatibility.json`](compatibility.json). Detecting an installed version never updates the tested list.
<!-- END_COMPATIBILITY -->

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
- **تشغيل سلس بدون نافذة أوامر واسترداد آمن**:
  - مُشغِّل **`Install-Arabic.vbs`** الخفي مع شريط تقدّم لعملية التثبيت تحت صلاحيات المسؤول (UAC)، وسجل استعادة تعاملي (WAL) مع حفظ صلاحيات المجلد (ACL) وتنفيذٍ متطابق في كلٍّ من المثبّت وأداة الإزالة المستقلة `Uninstall-Arabic.ps1`.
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

### حفظ سجل التشخيص / Save diagnostic log
تبويب «معاينة وتشخيص» مخفي حالياً. يتيح زر **حفظ سجل التشخيص** تصدير نسخة من `%APPDATA%\BambuStudio\arabic_hook.log` إلى المكان الذي تختاره، دون تغيير السجل الأصلي. يتطلب إنشاء هذا السجل تفعيل التسجيل في الوضع الكامل وإعادة تشغيل Bambu Studio؛ الوضع الآمن لا ينشئه.

**Save diagnostic log** exports an existing `arabic_hook.log` to a location you choose. Enable logging in Full Mode, save preferences and restart Bambu Studio before reproducing the issue. Safe Mode does not generate this runtime log. The Preview & Diagnostics tab is temporarily hidden.

---

## دليل التثبيت المحدث

### أولًا: تحضير سريع قبل البدء
1. تأكد من إغلاق **برنامج بامبو لاب (`Bambu Studio`)** تماماً (تحقق أيضًا من أيقونة شريط المهام بجانب الساعة).
2. حمّل الحزمة المناسبة من صفحة [الإصدارات (Releases)](../../releases).
3. **مهم جداً — فك الضغط أولًا:** انقر بزر الفأرة الأيمن على ملف `.zip` ← اختر **Extract All / استخراج الكل** إلى مجلد عادي قبل تشغيل أي ملف. *(إذا ظهرت علامة حظر من الإنترنت، افتح خصائص ملف الـ ZIP وضع علامة على **Unblock / إلغاء الحظر** قبل الاستخراج).*

---

### الطريقة الأولى: المثبّت الرسومي بنقرة واحدة (مُوصى به)
1. استخرج ملف **`BambuStudio-Arabic-Windows.zip`** بالكامل داخل مجلد مستقل.
2. شغّل **`Install-Arabic.vbs`** بالنقر المزدوج لفتح المثبّت دون نافذة PowerShell. يمكن أيضاً استخدام `Install-Arabic.bat`.
   - تظهر حالة العملية وشريط التقدم داخل المثبّت، بما في ذلك أثناء تشغيل العامل بصلاحيات المسؤول. تبقى نافذة موافقة Windows ‏(UAC) ظاهرة عند الحاجة.
   - Double-click **`Install-Arabic.vbs`** for a console-free installer. Installation stages and errors appear in the installer; Windows still requests UAC approval when required.
   - For command-line automation, use `Install-Arabic.bat -Silent ...` or `powershell -File Install-Arabic.ps1 -Silent ...` (or `-UpdateIfChanged` after upgrading Bambu Studio to re-apply saved preferences only if `BambuStudio.dll` changed). If Windows Script Host is unavailable, run `powershell -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File .\Install-Arabic.ps1`.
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

### خط وحجم الوضع الكامل / Full Mode font sizing

يشمل إعداد الخط والحجم الآن نصوص ImGui وخطوط نوافذ ويندوز الأصلية في **الوضع الكامل**، بما فيها خطوط AMS والإرسال. تُستخدم عائلة خطوط تدعم العربية وحد أدنى افتراضي قدره **12 نقطة** مع مراعاة كثافة الشاشة. أعد تشغيل Bambu Studio بعد حفظ التفضيلات أو تحديث DLL.

The Full Mode font/size controls now cover ImGui and Bambu's native HarmonyOS-based labels through Windows GDI and GDI+. Native labels use a DPI-aware **12-point minimum**, preserve bold/italic/underline styles, and measure and draw with the same replacement font. This targets the tiny Arabic text in AMS Settings and Send Print Job without changing stock font files or 3D text geometry.

Native dialogs use the installed **Tahoma**, **Segoe UI**, or **Arial** family for those presets (`UI+3D`). **Noto Sans Arabic**, additional Windows Arabic fonts, and custom `.ttf` files (`3D` scope) apply to Dear ImGui/3D overlays while native dialogs fall back to **Segoe UI** to fit fixed-height rows and avoid private GDI+ font cleanup failures — the installer warns the user and lets them choose whether to proceed or switch back to **Segoe UI**. Other font families, icons, and non-Arabic language sessions are excluded. Safe Mode is unchanged and does not load these hooks.

Fixed one-line Send dialog captions are kept concise in Full Mode: **تسوية السطح** (Auto Bed Leveling) and **ألوان خارجية** (external-spool multicolor). Detailed help text is retained. This avoids shrinking all Arabic text to fit two constrained rows. Safe Mode and the base translation catalog remain unchanged.

Advanced fallback: `native_fonts=0` in `%APPDATA%\BambuStudio\arabic_addon.ini` disables only the native override. `native_min_points` accepts 9–18 (default 12). These values survive saving preferences; restart Bambu Studio after changes. This is a local testing build, and final dialog layout/readability still needs your acceptance testing.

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

- **بعد تحديث Bambu Studio لإصدار أحدث:** أعد تشغيل **`Install-Arabic.vbs`** (أو `Install-Arabic.bat`) واضغط **تثبيت / تحديث التعريب**؛ أو شغّل `Install-Arabic.bat -Silent -UpdateIfChanged` لإعادة تطبيق تفضيلاتك المحفوظة تلقائيًا وتحديث النسخ الاحتياطية الخاصة بالإصدار الجديد عند تغيّر `BambuStudio.dll`.
- **الإزالة الكاملة واسترجاع اللغة الأصلية:** اضغط **إلغاء التثبيت** داخل المثبّت أو شغّل **`Uninstall-Arabic.ps1`** (سيزيل فقط الملفات المملوكة للإضافة ويستعيد النسخ الاحتياطية وإعداد اللغة السابق).
- **خطأ `'exist' is not recognized` عند تشغيل `Install-Arabic.bat`:** يعني أن الملف شُغّل مباشرةً من داخل عارض الـ ZIP دون استخراج؛ فك الضغط عن جميع الملفات إلى مجلد عادي أولًا ثم أعد التشغيل.
- **خطأ `dbgeng.dll ... Error status 0xc0e90002`:** حماية **Smart App Control** في ويندوز 11 تمنع مكتبة غير موقّعة تجاريًا؛ شغّل **`Install-Arabic.vbs`** (أو `Install-Arabic.bat`) وفعّل **«الوضع الآمن بدون مكتبة `dbgeng.dll`»** دون تعطيل أمان النظام.

---

### لغة النصوص في الوضع الآمن فقط / Safe Mode text policy

بدون مكتبة DLL، لا يستطيع خط ImGui الأصلي عرض العربية وربط حروفها في بعض
الأجزاء. لذلك تبقى **تلميحات شريط الأدوات أعلى المشهد، رسائل تقدم التقطيع،
ونصائح Daily Tips ونصوص المشهد غير المدعومة بالإنجليزية** بدلًا من `???`.
تظل القوائم الأصلية وصفحات الويب التي تدعم العربية معرّبة. وقد يظهر مصطلح مشترك
بالإنجليزية في قائمة أيضًا إذا استخدمه نفس مفتاح الترجمة داخل ImGui.

In **Safe Mode (Türkçe slot) only**, viewport toolbar tooltips, slicing-progress
messages, all bundled Daily Tips, and unsupported ImGui text stay English. Native
menus and web pages retain Arabic where supported. Shared gettext keys may also
appear in English in native controls. **Full Mode's Arabic catalog and DLL are unchanged.**
This fallback cannot translate user-entered model names or remote text that is not
part of the translation catalog.

---

## خيارات التخصيص وملفات الإعدادات

| الخيار | التفاصيل | مسار الحفظ |
| --- | --- | --- |
| **الخط والحجم (النوافذ و3D)** | خطوط معتمدة لكامل البرنامج (`Segoe UI` افتراضي `110%`، `Tahoma`، `Arial`) أو خطوط للعرض ثلاثي الأبعاد `[3D]` فقط (`Noto Sans Arabic`، خطوط العربية في ويندوز، أو `.ttf` مخصص مع معاينة بصرية وتنبيه توافق للنوافذ الأصلية) بمقياس `75%`–`160%` | `%APPDATA%\BambuStudio\arabic_addon.ini` |
| **مصطلحات الطباعة (48)** | افتراضي / نطق عربي صوتي / مرادف عربي / إنجليزي / مخصص (`مفرد / جمع` أو `مفرد\جمع`) | `%APPDATA%\BambuStudio\arabic_keywords.json` |
| **محضّر النص ثلاثي الأبعاد** | تبويب مستقل لتشكيل النص العربي وعكس اتجاهه بصريًا ونسخه مباشرةً إلى أداة `3D Text` (مفيد في الوضع الآمن بدون DLL) | يُنسخ إلى الحافظة |
| **RTL & التشكيل** | تفعيل/تعطيل ربط الحروف العربية في ImGui واتجاه RTL في الصفحات الداخلية | `arabic_addon.ini` |
| **سجل التشخيص** | معطّل افتراضياً؛ يُفعَّل من الواجهة فقط عند الحاجة لتتبع الأعطال | `%APPDATA%\BambuStudio\arabic_hook.log` |

---

## الأمان والشفافية (مهم جداً قبل التثبيت)

لأن النسخة الرسمية من **Bambu Studio** على ويندوز ترفض تحميل اللغة العربية وتفتقر خطوط العرض ثلاثي الأبعاد فيها للحروف العربية، يعتمد المشروع على مكتبة **`dbgeng.dll`** (مصدرها مفتوح بالكامل في [`runtime_hook/src/`](runtime_hook/src/)) لتفعيل اللغة العربية داخل الذاكرة وقت التشغيل **دون لمس `bambu-studio.exe` أو `BambuStudio.dll`** (ما يحافظ على التوقيع الرقمي الرسمي لشركة Bambu Lab).

- **بدون اتصال بالشبكة أو تتبع**: مكتبة `dbgeng.dll` لا تحتوي على أي كود شبكي، ولا ترسل أي بيانات، وتمرر نداءات النظام الأصلية إلى `System32\dbgeng.dll` فقط. (راجع [SECURITY.md](SECURITY.md) و[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)).
- **إشعار SmartScreen / مضاد الفيروسات**: لأن ملفات `dbgeng.dll` والسكربتات غير موقّعة بشهادة تجارية مدفوعة، قد يعرض Windows SmartScreen أو بعض برامج الحماية تحذيراً احترازياً عند التنزيل الأول.
- **التحقق والبناء الذاتي**: تُبنى حزم الإصدارات تلقائياً عبر GitHub Actions مع بصمات تحقق `SHA256SUMS.txt`، ويمكنك فحص الشيفرة وبناء `dbgeng.dll` محلياً عبر `runtime_hook\build.bat`.

---

## التغييرات المحلية والاختبار قبل النشر / Local testing

- **تعافٍ من الانقطاع:** تسجل العملية نيتها قبل تغيير الملفات وتستعيدها عند الفشل أو التشغيل التالي. لا تحذف ملف `.arabic-transaction.json` أو مجلدات `.arabic-recovery-*` يدويًا أثناء وجود مشكلة.
- **نسخ موثوقة:** لا تُستعاد نسخة احتياطية تغيّرت بصمتها. تبقى الملفات المعدّلة والنسخ غير المؤكدة مع سجلها للمراجعة؛ لا يُحذف مجلد العربية كاملًا أو ملف استبدله برنامج آخر.
- **حفظ سجل التشخيص:** زر لحفظ نسخة من `arabic_hook.log` في ملف محلي؛ تبويب المعاينة والتشخيص مخفي حالياً.
- **مشروع قبول:** [`Arabic-3D-Text-Acceptance.3mf`](docs/acceptance/Arabic-3D-Text-Acceptance.3mf) يحتوي ثماني حالات نص قابل للتحرير مع مجسمات مرجعية مستقلة. اتبع [`ACCEPTANCE.md`](docs/acceptance/ACCEPTANCE.md) لاختبار الكتابة والمؤشر والتراجع والحفظ وإعادة الفتح والتصدير.

The installer now journals operations, validates original backups, preserves changed
files, and reports independently verified runtime capabilities. **Save diagnostic log**
exports an existing `arabic_hook.log` to a chosen local file. The Preview & Diagnostics
tab is temporarily hidden. A minimal capability status file is saved
locally even when detailed logging is off; it contains feature flags and binary/process
identity only, never project text or account data.

All changes remain a **local testing revision** until your own acceptance checks pass.
See [developer checks and recovery guidance](docs/TESTING.md). Manual-copy packages
still cannot provide the installer's transaction/backup guarantees.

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
- **Zero dependencies & version-aware recovery**: `BambuStudio-Arabic-Windows.zip` (console-free 3-tab GUI installer with live visual font previews, `[3D]`-font compatibility warnings, Smart App Control preflight, 48-keyword customizer with `when_en` context scoping, and 3D Text Helper + Safe No-DLL fallback), `BambuStudio-Arabic-CopyToFolder.zip`, and `BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip` require no Python, gettext, or VC++ Redistributable (`dbgeng.dll` imports only standard Windows system DLLs: `KERNEL32.dll`, `USER32.dll`, `GDI32.dll`, `gdiplus.dll`).

| Path | Purpose |
| --- | --- |
| `Install-Arabic.vbs` / `Install-Arabic.bat` / `Install-Arabic.ps1` | Console-free launcher + UAC progress bar, zero-dependency 3-tab GUI Installer, `-UpdateIfChanged` update sync, live font preview, 48-Keyword customizer, and 3D Text Helper |
| `Recovery-Core.ps1` / `Compatibility.ps1` / `Diagnostics.ps1` | Shared WAL recovery engine + ACL snapshots, `compatibility.json` Smart App Control & version checks, and diagnostic bundle builder |
| `Uninstall-Arabic.ps1` | Ownership-aware clean uninstaller sharing `Recovery-Core.ps1` and version-checked backup/language restorer |
| `translations/BambuStudio_ar.po`, `.mo` & `BambuStudio_full.mo` | Arabic catalog (`6,516` strings: `6,467` translated, `49` intentionally English tokens/units, `0` untranslated prose; 6 Arabic plural forms) + compact Full Mode catalog |
| `translations/keywords_glossary.json`, `full_mode_compact_labels.json`, `safe_mode_fallback_sources.json` & `imgui_ascii_keys.json` | 48 curated 3D printing terms + Phonetic Arabic, `when_en` scoping, Full Mode compact labels, Safe Mode fallback policy, and ImGui key data |
| `translations/web_text_ar.json` & `device_page_html_ar.json` | Arabic strings for Home, Wizard & Device pages |
| `assets/fonts/` | Google `NotoSansArabic-Regular.ttf` & `NotoSansArabic-Bold.ttf` (`OFL.txt`) |
| `runtime_hook/` | C++20 source (`native_fonts`, ImGui shaping, RTL/BiDi, HMS backup) + MinHook (`LICENSE.txt`) + `build.bat` + `test_arabic_runtime.cpp` |
| `tools/` | `mo_compiler.py`, `patch_web_resources.py`, `build_full_mode_catalog.py`, `sync_recovery_core.py`, `update_compatibility_docs.py`, `update_for_new_version.py`, `package_release.py` |
| `tests/` & `docs/` | Automated C++, PO/MO/patch/license, PowerShell install/update/recovery/progress fixture suites, `docs/TESTING.md`, and `docs/acceptance/` 3MF fixtures |
| `upstream_patch/` | Verified C++ patch proposal (`git apply --check` clean) for `bambulab/BambuStudio` |

</details>
