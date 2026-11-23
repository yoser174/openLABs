"""Standalone executable entrypoint for PyInstaller."""

from __future__ import annotations

import sys

from hl7_bridge.cli import main

if __name__ == "__main__":
    raise SystemExit(main())
