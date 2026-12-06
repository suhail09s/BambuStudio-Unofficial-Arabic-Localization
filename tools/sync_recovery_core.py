"""Keep the standalone uninstaller self-contained without maintaining two engines."""
from pathlib import Path
import argparse
ROOT = Path(__file__).resolve().parents[1]
START = '# BEGIN_GENERATED_RECOVERY_CORE\n'
END = '# END_GENERATED_RECOVERY_CORE'

def sync(check=False):
    core = (ROOT / 'Recovery-Core.ps1').read_text(encoding='utf-8-sig').replace('\r\n', '\n')
    target = ROOT / 'Uninstall-Arabic.ps1'
    original = target.read_text(encoding='utf-8-sig').replace('\r\n', '\n')
    first, rest = original.split(START, 1)
    _, last = rest.split(END, 1)
    expected = first + START + core.rstrip() + '\n' + END + last
    if check:
        if original != expected:
            raise SystemExit('Standalone recovery engine is stale. Run python tools/sync_recovery_core.py')
    else:
        target.write_bytes(b'\xef\xbb\xbf' + expected.replace('\n', '\r\n').encode('utf-8'))

if __name__ == '__main__':
    args = argparse.ArgumentParser()
    args.add_argument('--check', action='store_true')
    sync(args.parse_args().check)
