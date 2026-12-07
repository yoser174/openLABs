"""Read-only measurement of the monthly glukometer (ExtTestID 1997) gap.

Shared by ``kinerja-dokter-pk verify-gap`` (portable exe) and
``scripts/verify_glukometer_gap.py`` (dev). Every Infinity statement goes
through the strict read-only guard in ``InfinityReadOnlyClient``; nothing is
written to either database.
"""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import text as _sql_text

from kinerja_dokter_pk.config import Settings
from kinerja_dokter_pk.db.engines import create_pg_engine
from kinerja_dokter_pk.db.infinity_client import InfinityReadOnlyClient
from kinerja_dokter_pk.db.infinity_repo import (
    InfinityDoctorValidationRepo,
    clean_str,
    parse_ts_datetime,
)

_FROM = (
    "FROM SQLUser.tResults r "
    "INNER JOIN SQLUser.tOrderTests ot ON ot.ID = r.rOrderTests "
    "INNER JOIN SQLUser.tOrders o ON o.ID = ot.rOrders"
)


def month_bounds(month: str) -> tuple[str, str]:
    """Return ``[YYYY-MM-01, next-month-01)`` as ISO date strings."""
    first = datetime.strptime(f"{month}-01", "%Y-%m-%d")
    nxt = (
        first.replace(year=first.year + 1, month=1)
        if first.month == 12
        else first.replace(month=first.month + 1)
    )
    return first.strftime("%Y-%m-%d"), nxt.strftime("%Y-%m-%d")


def _all_tests_reconciliation(
    settings: Settings,
    per_test: list[tuple],
    month_start: str,
    month_end: str,
) -> None:
    """Compare per-``ExtTestID`` volume: Infinity Nov vs ``tlyn_hsl_lab`` Nov.

    Count-based (aggregate on both sides) so no bulk row pull is needed; for an
    exact key-level diff on one code use the focus mode (``--test <code>``).
    """
    inf_orders: dict[str, int] = {}
    inf_results: dict[str, int] = {}
    for row in per_test:
        ext = "" if row[0] is None else str(row[0]).strip()
        if not ext:
            continue
        inf_results[ext] = int(row[1] or 0)
        inf_orders[ext] = int(row[2] or 0)

    try:
        engine = create_pg_engine(
            settings.resolved_openlab_db_url(),
            prepare_threshold=settings.pg_prepare_threshold,
        )
        try:
            with engine.connect() as conn:
                db_rows = conn.execute(
                    _sql_text(
                        "SELECT BTRIM(kd_tindakan_periksa) AS t, COUNT(*) "
                        "FROM lis.tlyn_hsl_lab "
                        "WHERE tgl_hasil >= CAST(:a AS timestamp) "
                        "AND tgl_hasil < CAST(:b AS timestamp) "
                        "AND send_status_2 = 1 "
                        "GROUP BY 1"
                    ),
                    {"a": month_start, "b": month_end},
                ).fetchall()
                db_cnt = {
                    str(t).strip(): int(c) for t, c in db_rows if t is not None
                }
        finally:
            engine.dispose()
    except Exception as exc:  # noqa: BLE001 - non-fatal
        print(f"\n[7] All-tests PG reconciliation FAILED: {exc}")
        return

    codes = sorted(set(inf_orders) | set(db_cnt))
    diff = {c: inf_orders.get(c, 0) - db_cnt.get(c, 0) for c in codes}
    total_inf = sum(inf_orders.values())
    total_db = sum(db_cnt.values())

    print("\n[7] All-tests reconciliation per ExtTestID (count-based):")
    print(f"    Infinity distinct orders, all codes : {total_inf}")
    print(f"    tlyn rows (send_status_2=1) Nov     : {total_db}")
    print(f"    Net diff (Infinity - tlyn)          : {total_inf - total_db:+d}")
    print("    ExtTestID | inf_ord |  db_rows |   diff")
    for code in sorted(codes, key=lambda c: diff[c], reverse=True)[:60]:
        print(
            f"    {code:>9} | {inf_orders.get(code, 0):>7} | "
            f"{db_cnt.get(code, 0):>8} | {diff[code]:>+6}"
        )
    if len(codes) > 60:
        print(f"    ... {len(codes) - 60} more codes")
    over_codes = sorted((c for c in codes if diff[c] < 0), key=lambda c: diff[c])[:15]
    if over_codes:
        print("    Top codes OVER in tlyn (Infinity fewest first):")
        print("    ExtTestID | inf_ord |  db_rows |   diff")
        for code in over_codes:
            print(
                f"    {code:>9} | {inf_orders.get(code, 0):>7} | "
                f"{db_cnt.get(code, 0):>8} | {diff[code]:>+6}"
            )
    short = sum(1 for c in codes if diff[c] > 0)
    over = sum(1 for c in codes if diff[c] < 0)
    print(f"    codes short in tlyn: {short}   codes over in tlyn: {over}")
    print(
        "    Tip: exact key diff for one code -> verify_gap.bat --month "
        f"{month_start[:7]} --test <code>"
    )


def measure_gap(
    settings: Settings,
    *,
    month: str = "2026-11",
    test_id: int = 1997,
    limit: int = 100_000,
    excel_total: int = 14497,
    db_total: int = 13192,
    all_tests: bool = False,
) -> int:
    """Run the read-only measurement and print a report. Returns process exit code."""
    try:
        month_start, month_end = month_bounds(month)
    except ValueError:
        print(f"ERROR: invalid --month {month!r}; expected YYYY-MM.")
        return 1

    test = str(int(test_id))
    nolock = "%NOLOCK " if settings.infinity_nolock else ""
    excluded = set(settings.parsed_excluded_prefixes())
    req_demos = set(settings.parsed_required_demo_ids())

    client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    repo = InfinityDoctorValidationRepo(client, settings)

    try:
        print(f"Infinity glukometer gap measurement  month={month}  test={test}")
        print(f"ValDate window: [{month_start}, {month_end})")
        print(f"Excluded sample prefixes: {sorted(excluded) or '(none)'}")
        print(
            f"Required demographics: doctor={settings.demographic_doctor_id} "
            f"req={sorted(req_demos)}"
        )
        print(f"Ping: {'OK' if client.ping() else 'FAIL'}")

        try:
            probe_sqls = [
                f"SELECT {nolock}TOP 1 r.ValDate, r.ValHour, r.TS_TSDateTime "
                "FROM SQLUser.tResults r WHERE r.ValDate IS NOT NULL",
                "SELECT TOP 1 r.ValDate, r.ValHour, r.TS_TSDateTime "
                "FROM SQLUser.tResults r WHERE r.ValDate IS NOT NULL",
            ]
            for sql in probe_sqls:
                try:
                    print(f"ValDate type sample: {client.fetch_all(sql)}")
                    break
                except Exception:  # noqa: BLE001 - try next variant
                    continue
            else:
                print("ValDate probe: all variants failed (continuing)")
        except Exception as exc:  # noqa: BLE001 - diagnostic probe
            print(f"ValDate probe failed: {exc}")

        try:
            total_all = client.fetch_all(
                f"SELECT {nolock}COUNT(*) {_FROM} "
                "WHERE r.ValDate IS NOT NULL AND o.ExtSampleID IS NOT NULL "
                f"AND r.ValDate >= '{month_start}' AND r.ValDate < '{month_end}'"
            )
            print(f"\n[1] All validated results, ValDate in month      : {total_all[0][0] if total_all else '?'}")
        except Exception as exc:  # noqa: BLE001 - keep report alive
            print(f"\n[1] All validated results, ValDate in month      : ERROR {exc}")

        try:
            rows = client.fetch_all(
                f"SELECT {nolock}TOP {int(limit)} "
                "r.ID, o.ID1, o.ExtSampleID, ot.ExtTestID, r.ValDate, r.ValHour, r.TS_TSDateTime, "
                "r.RegisterDate "
                f"{_FROM} "
                f"WHERE ot.ExtTestID = '{test}' "
                "AND r.ValDate IS NOT NULL AND o.ExtSampleID IS NOT NULL "
                f"AND r.ValDate >= '{month_start}' AND r.ValDate < '{month_end}' "
                "ORDER BY r.TS_TSDateTime ASC"
            )
        except Exception as exc:  # noqa: BLE001 - report concisely
            print(f"[2] Results for test {test} query FAILED: {exc}")
            return 1
        hit_limit = len(rows) >= int(limit)
        print(
            f"[2] Results for test {test} in month          : {len(rows)}"
            + ("  (HIT LIMIT; raise --limit)" if hit_limit else "")
        )

        order_ids = {clean_str(row[1]) for row in rows if len(row) > 1 and clean_str(row[1])}
        print(f"    Distinct orders (o.ID1)              : {len(order_ids)}")

        doctor_names = repo.get_doctor_names()
        demo_map = repo.fetch_order_demographics(sorted(order_ids))

        buckets = {
            "kept_qualified": 0,
            "kept_no_demo": 0,
            "excl_qualified": 0,
            "excl_no_demo": 0,
        }
        null_sample = 0
        excl_qualified_ts: list[datetime] = []
        for row in rows:
            sample = clean_str(row[2])
            order_id = clean_str(row[1]) if len(row) > 1 else ""
            if not sample:
                null_sample += 1
                continue
            is_excl = bool(excluded) and sample[:4] in excluded
            dinfo = demo_map.get(order_id)
            qualified = bool(
                dinfo
                and dinfo.doctor_code
                and req_demos.issubset(dinfo.present_demo_ids)
                and doctor_names.get(dinfo.doctor_code)
            )
            key = ("excl_" if is_excl else "kept_") + ("qualified" if qualified else "no_demo")
            buckets[key] += 1
            if is_excl and qualified:
                ts_val = parse_ts_datetime(row[6]) if len(row) > 6 else None
                if ts_val is not None:
                    excl_qualified_ts.append(ts_val)

        kept_qualified = buckets["kept_qualified"]
        excl_qualified = buckets["excl_qualified"]

        print(f"\n[3] Breakdown for test {test} ({month_start} to {month_end}):")
        print(
            f"    kept (prefix OK) + fully qualified   : {kept_qualified}   "
            "<- what the bridge should have written"
        )
        print(f"    kept (prefix OK) + demo missing      : {buckets['kept_no_demo']}")
        print(
            f"    excluded prefix  + fully qualified   : {excl_qualified}   "
            "<- recoverable by removing the prefix filter"
        )
        print(f"    excluded prefix  + demo missing      : {buckets['excl_no_demo']}")
        if null_sample:
            print(f"    NULL/blank ExtSampleID (never synced): {null_sample}")

        print("\n[4] Verdict vs references:")
        print(f"    Excel total for test {test}        : {excel_total}")
        print(f"    tlyn_hsl_lab total for test {test} : {db_total}")
        print(
            f"    Infinity kept_qualified             : {kept_qualified}   "
            f"(delta vs DB: {kept_qualified - db_total:+d})"
        )
        print(f"    Infinity excl_qualified             : {excl_qualified}   (candidate to recover)")
        print(
            f"    kept+demo-missing                   : {buckets['kept_no_demo']}   "
            "(NOT fixed by prefix change)"
        )

        if excl_qualified_ts:
            month_end_dt = datetime.strptime(month_end, "%Y-%m-%d")
            after_month = sum(1 for t in excl_qualified_ts if t >= month_end_dt)
            print("\n[4b] Recoverable rows (excl + qualified) validation-timestamp spread:")
            print(f"     TS_TSDateTime min : {min(excl_qualified_ts).isoformat(sep=' ')}")
            print(f"     TS_TSDateTime max : {max(excl_qualified_ts).isoformat(sep=' ')}")
            print(
                f"     validated on/after {month_end} : {after_month}   "
                "<- replay --to must reach this"
            )
            print(f"     => safe backfill bound: --from {month_start} --to <max TS date above>")

        # ---- OpenLab PostgreSQL reconciliation (read-only) ----
        try:
            infinity_keys = {
                (clean_str(r[2]), clean_str(r[3]))
                for r in rows
                if clean_str(r[2]) and clean_str(r[3])
            }
            ts_by_key: dict[tuple[str, str], datetime | None] = {}
            reg_by_key: dict[tuple[str, str], datetime | None] = {}
            for r in rows:
                key = (clean_str(r[2]), clean_str(r[3]))
                if key[0] and key[1] and key not in ts_by_key:
                    ts_by_key[key] = parse_ts_datetime(r[6]) if len(r) > 6 else None
                    reg_by_key[key] = parse_ts_datetime(r[7]) if len(r) > 7 else None

            engine = create_pg_engine(
                settings.resolved_openlab_db_url(),
                prepare_threshold=settings.pg_prepare_threshold,
            )
            try:
                with engine.connect() as conn:
                    params = {"a": month_start, "b": month_end}
                    db_rows = conn.execute(
                        _sql_text(
                            "SELECT BTRIM(no_pendaftaran_lab), BTRIM(kd_tindakan_periksa) "
                            "FROM lis.tlyn_hsl_lab "
                            "WHERE tgl_hasil >= CAST(:a AS timestamp) "
                            "AND tgl_hasil < CAST(:b AS timestamp) "
                            "AND send_status_2 = 1"
                        ),
                        params,
                    ).fetchall()
                    db_keys = {
                        (str(a).strip(), str(b).strip())
                        for a, b in db_rows
                        if a is not None and b is not None
                    }
                    db_total = conn.execute(
                        _sql_text(
                            "SELECT COUNT(*) FROM lis.tlyn_hsl_lab "
                            "WHERE tgl_hasil >= CAST(:a AS timestamp) "
                            "AND tgl_hasil < CAST(:b AS timestamp) "
                            "AND send_status_2 = 1"
                        ),
                        params,
                    ).scalar()

                    st = conn.execute(
                        _sql_text(
                            "SELECT watermark_ts, watermark_id, last_error, updated_at "
                            "FROM lis.kinerja_dokter_pk_state WHERE stream_name = :s"
                        ),
                        {"s": settings.stream_name},
                    ).fetchone()

                    missing = infinity_keys - db_keys
                    regs = sorted({k[0] for k in missing if k[0]})
                    wl: set[tuple[str, str]] = set()
                    for i in range(0, len(regs), 1000):
                        chunk = regs[i : i + 1000]
                        wl_rows = conn.execute(
                            _sql_text(
                                "SELECT BTRIM(no_pendaftaran), BTRIM(kd_tindakan) "
                                "FROM lis.worklist_tindakan "
                                "WHERE no_pendaftaran = ANY(:regs)"
                            ),
                            {"regs": chunk},
                        ).fetchall()
                        for a, b in wl_rows:
                            if a is not None and b is not None:
                                wl.add((str(a).strip(), str(b).strip()))
            finally:
                engine.dispose()

            wm = st[0] if st else None
            missing_in_wl = [k for k in missing if k in wl]
            missing_no_wl = [k for k in missing if k not in wl]
            ts_vals = [ts_by_key.get(k) for k in missing]
            ts_after = [t for t in ts_vals if t is not None and wm is not None and t > wm]
            ts_before = [t for t in ts_vals if t is not None and wm is not None and t <= wm]
            ts_none = sum(1 for t in ts_vals if t is None)

            print("\n[6] OpenLab reconciliation (PG, read-only):")
            print(f"    tlyn total Nov (send_status_2=1)     : {db_total}")
            print(f"    Infinity test {test} keys            : {len(infinity_keys)}")
            print(f"    tlyn Nov test {test} keys            : {len(db_keys & infinity_keys)} of {len(db_keys)}")
            print(f"    MISSING from tlyn (Infinity - DB)    : {len(missing)}")
            print(f"      in worklist_tindakan (reg,kd)      : {len(missing_in_wl)}")
            print(f"      NOT in worklist                    : {len(missing_no_wl)}   <- skipped by skip_missing_order")
            if wm is not None:
                print(f"    bridge watermark_ts                  : {wm.isoformat(sep=' ')} (updated_at={st[3]})")
                print(f"      missing with TS >  watermark       : {len(ts_after)}   <- never processed (lag)")
                print(f"      missing with TS <= watermark       : {len(ts_before)}   <- processed but dropped")
                if ts_after:
                    print(
                        "      TS>wm range                        : "
                        f"{min(ts_after).isoformat(sep=' ')} .. {max(ts_after).isoformat(sep=' ')}"
                    )
            if ts_none:
                print(f"    missing rows with no TS_TSDateTime   : {ts_none}")

            lookback = int(settings.index_lookback_days)
            lags: list[int] = []
            for key in missing:
                reg = reg_by_key.get(key)
                ts = ts_by_key.get(key)
                if reg is not None and ts is not None:
                    lags.append((ts.date() - reg.date()).days)
            if lags:
                over_lb = sum(1 for d in lags if d > lookback)
                print(
                    "\n[6c] Missing-row registration lag (TS validation date - RegisterDate):"
                )
                print(f"    measured rows                        : {len(lags)}")
                print(f"    min / max lag (days)                 : {min(lags)} / {max(lags)}")
                print(f"    lag > KDP_INDEX_LOOKBACK_DAYS ({lookback})    : {over_lb}   "
                      "<- unreachable with current window")
                print(f"    lag <= {lookback} (within window)          : {len(lags) - over_lb}")
                print(
                    "    If most are > lookback, raise KDP_INDEX_LOOKBACK_DAYS "
                    "(e.g. 90) and replay backfill."
                )

            if st and st[2]:
                print(f"    last_error                           : {st[2]}")
        except Exception as exc:  # noqa: BLE001 - non-fatal
            print(f"\n[6] OpenLab reconciliation FAILED: {exc}")

        per_test: list[tuple] = []
        try:
            per_test = client.fetch_all(
                f"SELECT {nolock}ot.ExtTestID, COUNT(*), COUNT(DISTINCT o.ExtSampleID) "
                f"{_FROM} "
                "WHERE r.ValDate IS NOT NULL AND o.ExtSampleID IS NOT NULL "
                f"AND r.ValDate >= '{month_start}' AND r.ValDate < '{month_end}' "
                "GROUP BY ot.ExtTestID"
            )
            per_test.sort(key=lambda r: r[1] or 0, reverse=True)
            print("\n[5] Per-ExtTestID volume for the month (top 300):")
            print("    ExtTestID | results | orders")
            for row in per_test[:300]:
                ext = "" if row[0] is None else str(row[0])
                print(f"    {ext:>9} | {row[1]:>7} | {row[2]:>6}")
        except Exception as exc:  # noqa: BLE001 - non-fatal summary
            print(f"\n[5] Per-ExtTestID volume FAILED: {exc}")

        if all_tests:
            _all_tests_reconciliation(settings, per_test, month_start, month_end)
    except Exception as exc:  # noqa: BLE001 - report concisely for the portable exe
        print(f"ERROR: measurement failed: {exc}")
        return 1
    finally:
        client.close()

    return 0
