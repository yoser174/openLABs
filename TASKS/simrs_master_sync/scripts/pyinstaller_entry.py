"""PyInstaller entry script for the portable simrs-master-sync executable."""

from __future__ import annotations

from simrs_master_sync.cli import main

if __name__ == "__main__":
    raise SystemExit(main())
