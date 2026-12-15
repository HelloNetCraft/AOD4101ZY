#!/usr/bin/env python3
"""Top-level CLI wrapper for Airtel Zyxel NR7002 / AOD4101ZYR Customisation & OpenWrt Toolkit."""

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent
SRC = ROOT / "src"
if str(SRC) not in sys.path:
    sys.path.insert(0, str(SRC))

from odu_manager.cli import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
