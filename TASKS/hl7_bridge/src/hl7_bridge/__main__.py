"""Module entrypoint for ``python -m hl7_bridge``."""

from __future__ import annotations

import sys

from hl7_bridge.cli import main

if __name__ == "__main__":
    sys.exit(main())
