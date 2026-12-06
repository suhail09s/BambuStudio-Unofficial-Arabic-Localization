"""Render recorded compatibility metadata; never infer tested status from an installed build."""
from pathlib import Path
import argparse,json,re
ROOT=Path(__file__).resolve().parents[1]
START='<!-- BEGIN_COMPATIBILITY -->'
END='<!-- END_COMPATIBILITY -->'
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--check',action='store_true');args=parser.parse_args()
    info=json.loads((ROOT/'compatibility.json').read_text(encoding='utf-8'))
    latest=info['latest_tested_version'];versions=', '.join(f'`{v}`' for v in info['tested_versions'])
    block=f'''{START}
## توافق إصدارات Bambu Studio

- **آخر إصدار مختبَر من Bambu Studio:** `{latest}` ({info['platform']}).
- **الإصدارات المختبَرة المسجّلة:** {versions}.
- يعرض المثبّت الإصدار المثبّت على جهازك بجانب آخر إصدار مختبَر، وتُوسَم الإصدارات الأحدث أو غير المدرجة بأنها **غير مختبَرة** (ولا يعني ذلك عدم عملها؛ إذ تستمر الترجمة بالعمل وتبقى النصوص الجديدة بالإنجليزية لحين تحديث الترجمة).
- **حالة التحقق (`{info['recorded_on']}`):** تم اعتماد التوافق لإصدار `{latest}` على `{info['platform']}`.
- **مصدر بيانات التوافق:** [`compatibility.json`](compatibility.json) (اكتشاف الإصدار المثبّت لا يعدّل قائمة الإصدارات المختبَرة تلقائيًا).
{END}'''
    path=ROOT/'README.md';original=path.read_text(encoding='utf-8')
    if START in original:
        expected=re.sub(re.escape(START)+r'.*?'+re.escape(END),lambda _:block,original,flags=re.S)
    else:
        pos=original.index('## ');expected=original[:pos]+block+'\n\n---\n\n'+original[pos:]
    if args.check:
        if expected!=original:raise SystemExit('README compatibility block is stale; run tools/update_compatibility_docs.py')
    else:path.write_text(expected,encoding='utf-8',newline='\n')
if __name__=='__main__':main()
