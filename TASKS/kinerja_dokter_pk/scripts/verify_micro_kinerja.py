"""Read-only verification of the microbiology (MK) validation source in Cobas Infinity.

Run this on a host that has the InterSystems ODBC driver + DSN configured:

    uv run python scripts/verify_micro_kinerja.py --days 30

Every statement goes through ``assert_readonly_sql``; nothing is written.
Exit code is 0 when all checks executed (individual failures are printed).
"""

from __future__ import annotations

import argparse
import sys
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from kinerja_dokter_pk.config import Settings  # noqa: E402
from kinerja_dokter_pk.db.infinity_client import InfinityReadOnlyClient  # noqa: E402


def _compact(dt: datetime) -> str:
    return dt.strftime("%Y%m%d%H%M%S")


def _check(client: InfinityReadOnlyClient, label: str, sql: str) -> None:
    print(f"\n--- {label}")
    print(f"SQL: {sql.strip()}")
    try:
        rows = client.fetch_all(sql)
    except Exception as exc:  # noqa: BLE001 - report and continue
        print(f"ERROR: {exc}")
        return
    if not rows:
        print("(0 rows)")
        return
    for row in rows[:20]:
        print("  " + " | ".join("" if v is None else str(v) for v in row))
    if len(rows) > 20:
        print(f"  ... {len(rows) - 20} more rows")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read-only MK verification for Cobas Infinity.")
    parser.add_argument("--days", type=int, default=30, help="Lookback window in days (default: 30).")
    parser.add_argument("--env-file", type=Path, default=None)
    args = parser.parse_args(argv)

    settings = Settings(_env_file=args.env_file)
    since = _compact(datetime.now() - timedelta(days=args.days))
    client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )

    try:
        print(f"Infinity MK verification (since TS_TSDateTime >= {since})")
        print(f"Ping: {'OK' if client.ping() else 'FAIL'}")

        _check(
            client,
            "1. tmicOrderTestsTS TS_TSDateTime sample (format check)",
            "SELECT TOP 1 %NOLOCK TS_TSDateTime, ValDDate, ValDHour, ValDUser "
            "FROM SQLUser.tmicOrderTestsTS WHERE TS_TSDateTime IS NOT NULL",
        )
        _check(
            client,
            "2. Join key tmicOrderTestsTS.rOrderTests -> tOrderTests.ID (expect ~0)",
            "SELECT %NOLOCK COUNT(*) FROM SQLUser.tmicOrderTestsTS ts "
            "INNER JOIN SQLUser.tOrderTests ot ON ot.ID = ts.rOrderTests "
            f"WHERE ts.TS_TSDateTime >= '{since}'",
        )
        _check(
            client,
            "3. Join key tmicOrderTestsTS.rOrderTests -> tOrderTests.ID1 (expect all rows)",
            "SELECT %NOLOCK COUNT(*) FROM SQLUser.tmicOrderTestsTS ts "
            "INNER JOIN SQLUser.tOrderTests ot ON ot.ID1 = ts.rOrderTests "
            f"WHERE ts.TS_TSDateTime >= '{since}'",
        )
        _check(
            client,
            "4. MK validation volume + duplicate ratio in window",
            "SELECT %NOLOCK COUNT(*), COUNT(DISTINCT ts.rOrderTests) "
            "FROM SQLUser.tmicOrderTestsTS ts "
            f"WHERE ts.TS_TSDateTime >= '{since}' AND ts.ValDDate IS NOT NULL",
        )
        _check(
            client,
            "5. Latest 5 MK validations with order/sample identifiers",
            "SELECT TOP 5 %NOLOCK ts.TS_TSDateTime, ts.ValDDate, ts.ValDHour, ts.ValDUser, "
            "o.ExtSampleID, ot.ExtTestID "
            "FROM SQLUser.tmicOrderTestsTS ts "
            "INNER JOIN SQLUser.tOrderTests ot ON ot.ID1 = ts.rOrderTests "
            "INNER JOIN SQLUser.tOrders o ON o.ID = ot.rOrders "
            f"WHERE ts.TS_TSDateTime >= '{since}' AND ts.ValDDate IS NOT NULL "
            "ORDER BY ts.TS_TSDateTime DESC",
        )
        _check(
            client,
            "6. Demographic coverage on MK-validated orders (115=doctor, 116=rujukan, 123/124=required)",
            "SELECT %NOLOCK d.rDemographics, COUNT(DISTINCT o.ExtSampleID) "
            "FROM SQLUser.tmicOrderTestsTS ts "
            "INNER JOIN SQLUser.tOrderTests ot ON ot.ID1 = ts.rOrderTests "
            "INNER JOIN SQLUser.tOrders o ON o.ID = ot.rOrders "
            "INNER JOIN SQLUser.tOrderDemographics d ON d.rOrders = o.ID "
            f"WHERE ts.TS_TSDateTime >= '{since}' AND d.rDemographics IN (115, 116, 123, 124) "
            "GROUP BY d.rDemographics ORDER BY d.rDemographics",
        )
        _check(
            client,
            "7. MK test mix (top prefixes, to confirm 5xxx/7xxx/8xxx/9xxx/6000 assumption)",
            "SELECT TOP 20 %NOLOCK t.TestID, COUNT(*) "
            "FROM SQLUser.tmicOrderTestsTS ts "
            "INNER JOIN SQLUser.tOrderTests ot ON ot.ID1 = ts.rOrderTests "
            "INNER JOIN SQLUser.tTests t ON t.ID = ot.rTests "
            f"WHERE ts.TS_TSDateTime >= '{since}' AND ts.ValDDate IS NOT NULL "
            "GROUP BY t.TestID ORDER BY COUNT(*) DESC",
        )
    finally:
        client.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())