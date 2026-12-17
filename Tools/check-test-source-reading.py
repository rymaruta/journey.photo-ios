#!/usr/bin/env python3
"""`Tools/source_reading_ratchet.py` を呼ぶだけの入口（使い方はそちらの先頭）。"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import source_reading_ratchet  # noqa: E402

sys.exit(source_reading_ratchet.main(sys.argv[1:]))
