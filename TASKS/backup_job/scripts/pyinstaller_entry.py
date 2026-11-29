"""Standalone executable entrypoint for PyInstaller."""

from __future__ import annotations

from openlab_backup.cli import main

if __name__ == "__main__":
    raise SystemExit(main())