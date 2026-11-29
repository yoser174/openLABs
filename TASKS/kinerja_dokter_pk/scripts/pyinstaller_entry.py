"""PyInstaller entrypoint for portable ``kinerja-dokter-pk.exe``."""

from kinerja_dokter_pk.cli import main

if __name__ == "__main__":
    raise SystemExit(main())
