# التعريب غير الرسمي لبرنامج Bambu Studio — Unofficial Arabic Localization

واجهة عربية شاملة (غير رسمية ومجتمعية) لبرنامج **Bambu Studio** على نظام ويندوز، مصممة لتكون **آمنة، قابلة للتخصيص، وسهلة التثبيت أو النسخ المباشر** دون أي تعديل على الملفات التنفيذية الأصلية للبرنامج.

> **تنويه:** هذا مشروع مجتمعي **غير رسمي** وغير تابع لشركة Bambu Lab.

[![بناء حزمة ويندوز](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6)](#طرق-التثبيت-السهلة)
[![بدون تعديل الملفات الأصلية](https://img.shields.io/badge/Signed%20Binaries-Preserved-00AE42)](#الأمان-والشفافية)
[![الترخيص](https://img.shields.io/badge/License-AGPL--3.0-blue)](LICENSE)

---

## المميزات الرئيسية

- **تعريب كامل للقوائم والإعدادات (6,517 نصاً)**: القوائم الرئيسية، التفضيلات، شريط العمليات، نوافذ الطابعة والأخطاء (HMS)، وصفحة البداية والأجهزة.
- **دعم العربية داخل واجهة العرض ثلاثي الأبعاد (Dear ImGui)**: ربط الحروف العربية واتجاه اليمين إلى اليسار (BiDi + RTL) في لوحات معاينة التقطيع والتلميحات والأدوات.
- **قراءة أوضح للخطوط**: ضبط **`Segoe UI` بحجم `110%`** كخيار افتراضي، مع مقاسات مرنة من **`75%` إلى `160%`** أو اختيار خط مخصص (مثل `Noto Sans Arabic` أو `Tahoma` أو أي ملف `.ttf`).
- **تخصيص 36 مصطلح طباعة ثلاثية الأبعاد + النطق الصوتي**:
  - حافظ على الترجمة العربية الافتراضية، أو اختر **النطق الصوتي العربي** (مثل: `سيم` لـ *Seam*، `إكسترودر` لـ *Extruder*، `فيلامنت` لـ *Filament*، `نوزل` لـ *Nozzle*)، أو مرادفاً شائعاً (مثل `غرزة / غرز` أو `حشو`)، أو الإبقاء بالإنجليزية، أو إدخال **نص مخصص (مفرد / جمع)** مع دعم البحث الفوري وأزرار التبديل الجماعي.
- **صديق للتحديثات ومجاني بالكامل**: بدون أي متطلبات برمجية مسبقة (لا يحتاج Python أو أدوات تطوير على جهاز المستخدم).

---

## لقطات شاشة

### واجهة Bambu Studio باللغة العربية
![واجهة Bambu Studio العربية](docs/screenshots/bambu-arabic-ui.png)

### المثبّت بنقرة واحدة — اختيار الخطوط والحجم (`Segoe UI 110%`)
![تبويب التثبيت والخطوط](docs/screenshots/installer-fonts.png)

### تخصيص 36 مصطلح طباعة (الافتراضي، مرادفات عربية، نطق صوتي، ومخصص)
![تبويب مصطلحات الطباعة](docs/screenshots/installer-keywords.png)

---

## طرق التثبيت السهلة

اختر إحدى الطريقتين التاليتين من صفحة [الإصدارات (Releases)](../../releases):

### الطريقة الأولى: المثبّت بنقرة واحدة (مُوصى به — يدعم التخصيص الكامل)
1. أغلق **Bambu Studio** تماماً.
2. نزّل ملف **`BambuStudio-Arabic-Windows.zip`** وفك الضغط عنه *(تنبيه: في حال ظهرت رسالة حماية، اضغط بزر الفأرة الأيمن على ملف الـ ZIP ← خصائص ← إلغاء الحظر Unblock قبل فك الضغط)*.
3. شغّل **`Install-Arabic.bat`** لتفتح لك نافذة عربية/إنجليزية تتيح لك:
   - تغيير الخط والمقاس (`75%`–`160%`).
   - تخصيص 36 مصطلح طباعة أو تفعيل **نطق عربي للكل (صوتي)**.
   - تفعيل اتجاه RTL في صفحة البداية والأجهزة، وتعيين العربية لغةً افتراضية تلقائياً.
4. اضغط **تثبيت / تحديث التعريب** (وافق على نافذة صلاحيات المسؤول UAC)، ثم شغّل **Bambu Studio**.

### الطريقة الثانية: النسخ المباشر بدون مثبّت (نسخ ولصق في المجلد)
لمن يفضّل عدم تشغيل أي ملفات `.bat` أو سكربتات:
1. أغلق **Bambu Studio** تماماً.
2. نزّل ملف **`BambuStudio-Arabic-CopyToFolder.zip`** (أو **`BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip`** إذا كان جهازك مفعّلاً عليه Smart App Control).
3. انسخ محتوياته والصقها داخل مجلد تثبيت Bambu Studio (عادةً `C:\Program Files\Bambu Studio\`).
4. افتح **Bambu Studio** ← **Preferences (التفضيلات)** ← **Language (اللغة)** ← اختر **العربية** (أو **Türkçe** لنسخة الوضع الآمن بدون DLL) ثم أعد تشغيل البرنامج.

*(ملاحظة: الطريقة الأولى تمنحك ميزات إضافية مثل تعديل `text.js` لصفحة البداية باتجاه RTL وتجميع المصطلحات المخصصة في ملف `.mo` تلقائياً).*

### حل خطأ `0xc0e90002` (Smart App Control) على بعض أجهزة ويندوز 11
إذا ظهرت رسالة `dbgeng.dll ... Error status 0xc0e90002` فهذا يعني أن حماية **Smart App Control** في ويندوز 11 تمنع أي ملف `.dll` غير موقّع تجارياً. لديك حلّان سريعان:
- **الحل الأسهل (بدون تعديل إعدادات ويندوز):** شغّل `Install-Arabic.bat` وفعّل خيار **«الوضع الآمن بدون مكتبة dbgeng.dll»** (سيكتشفه المثبّت تلقائياً ويُظهر العربية في القوائم والإعدادات والويب مع إبقاء نصوص 3D بالإنجليزية)، أو استخدم حزمة **`BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip`**.
- **الحل الكامل (لتعريب نصوص 3D أيضاً):** افتح **أمن ويندوز (Windows Security)** ← **التحكم في التطبيقات والمتصفح** ← **Smart App Control** ← اختر **Off** (إيقاف)، وأعد تشغيل الجهاز ثم ثبّت التعريب الكامل.

---

## خيارات التخصيص

| الخيار | التفاصيل | أين يُحفظ؟ |
| --- | --- | --- |
| **الخط والحجم (3D)** | `Segoe UI` (`110%` افتراضي)، `Noto Sans Arabic`، `Tahoma`، `Arial`، أو أي ملف `.ttf` بمقياس `75%`–`160%` | `%APPDATA%\BambuStudio\arabic_addon.ini` |
| **مصطلحات الطباعة (36)** | افتراضي / نطق عربي صوتي / مرادف عربي / إنجليزي / مخصص (`مفرد / جمع` أو `مفرد\جمع`) | `%APPDATA%\BambuStudio\arabic_keywords.json` |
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

Full Arabic UI localization for **Bambu Studio** on Windows:
- **Non-destructive**: Preserves signed `bambu-studio.exe` and `BambuStudio.dll`; discovers hooks dynamically via `.pdata` and string XREFs.
- **Zero dependencies for end users**: `BambuStudio-Arabic-Windows.zip` (GUI installer + Safe No-DLL fallback + font/keyword customizer), `BambuStudio-Arabic-CopyToFolder.zip`, and `BambuStudio-Arabic-CopyToFolder-SafeNoDLL.zip` (bypasses Smart App Control `0xc0e90002`) require no Python, gettext, or VC++ Redistributable (`dbgeng.dll` imports only `KERNEL32.dll`).

| Path | Purpose |
| --- | --- |
| `Install-Arabic.bat` / `Install-Arabic.ps1` | Zero-dependency 2-tab GUI Installer, Font & 36-Keyword customizer, pure-PS `.mo` compiler |
| `Uninstall-Arabic.ps1` | Clean uninstaller and backup restorer |
| `translations/BambuStudio_ar.po` & `.mo` | Full Arabic translation catalog (6,517 entries, UTF-8) |
| `translations/keywords_glossary.json` | 36 curated 3D printing terms + Phonetic Arabic & clitic rules |
| `translations/web_text_ar.json` & `device_page_html_ar.json` | Arabic strings for Home, Wizard & Device pages |
| `assets/fonts/` | Google `NotoSansArabic-Regular.ttf` & `NotoSansArabic-Bold.ttf` (OFL) |
| `runtime_hook/` | C++20 source + MinHook + `build.bat` for `dbgeng.dll` |
| `tools/` | `mo_compiler.py`, `patch_web_resources.py`, `update_for_new_version.py`, `package_release.py` |
| `upstream_patch/` | Upstream C++ patch proposal for `bambulab/BambuStudio` |

</details>
