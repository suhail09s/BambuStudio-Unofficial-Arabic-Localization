#!/usr/bin/env python3
"""
Updates BambuStudio_ar.po and BambuStudio.mo against the latest BambuStudio.pot
from GitHub (or a local .pot file) for future versions of Bambu Studio.
"""

from __future__ import annotations

import argparse
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mo_compiler import compile_mo, merge_pot

UPSTREAM_POT_URL = "https://raw.githubusercontent.com/bambulab/BambuStudio/master/bbl/i18n/BambuStudio.pot"


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parser = argparse.ArgumentParser(description="Merge BambuStudio_ar.po with a newer BambuStudio.pot and recompile .mo")
    parser.add_argument("--pot", default="", help="Local path to BambuStudio.pot (omit to download latest from GitHub)")
    parser.add_argument("--po", default=os.path.join(root, "translations", "BambuStudio_ar.po"))
    parser.add_argument("--mo", default=os.path.join(root, "translations", "BambuStudio.mo"))
    args = parser.parse_args()

    pot_path = args.pot
    if not pot_path:
        pot_path = os.path.join(root, "translations", "BambuStudio.pot.latest")
        print(f"Downloading latest BambuStudio.pot from {UPSTREAM_POT_URL} ...")
        urllib.request.urlretrieve(UPSTREAM_POT_URL, pot_path)

    kept, missing = merge_pot(args.po, pot_path, args.po)
    compiled = compile_mo(args.po, args.mo)
    print(f"Updated {args.po}: {kept} preserved, {missing} new/untranslated strings.")
    print(f"Compiled {compiled} active strings -> {args.mo}")


if __name__ == "__main__":
    main()
