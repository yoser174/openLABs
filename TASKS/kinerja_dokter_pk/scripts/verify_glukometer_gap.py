"""Dev wrapper for the read-only glukometer gap measurement.

The same logic also ships as ``kinerja-dokter-pk verify-gap`` in the portable
exe, so this script just parses args and delegates.

    .venv\\Scripts\\python.exe scripts\\verify_glukometer_gap.py --month 2026-11
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from kinerja_dokter_pk.config import Settings  # noqa: E402
from kinerja_dokter_pk.verify_gap import measure_gap  # noqa: E402


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Read-only Infinity measurement of the monthly glukometer gap."
    )
    parser.add_argument("--month", default="2026-11", help="Month to measure, YYYY-MM (default 2026-11).")
    parser.add_argument("--test", type=int, default=1997, help="ExtTestID for glukometer (default 1997).")
    parser.add_argument("--limit", type=int, default=100_000, help="Max result rows to pull for the focus test.")
    parser.add_argument("--excel-total", type=int, default=14497, help="Reference total from Excel for --test.")
    parser.add_argument("--db-total", type=int, default=13192, help="Reference total currently in tlyn_hsl_lab for --test.")
    parser.add_argument(
        "--all-tests",
        action="store_true",
        help="Also reconcile every ExtTestID for the month and split the gap.",
    )
    parser.add_argument("--env-file", type=Path, default=None)
    args = parser.parse_args(argv)

    settings = Settings(_env_file=args.env_file)
    return measure_gap(
        settings,
        month=args.month,
        test_id=args.test,
        limit=args.limit,
        excel_total=args.excel_total,
        db_total=args.db_total,
        all_tests=bool(args.all_tests),
    )


if __name__ == "__main__":
    raise SystemExit(main())
