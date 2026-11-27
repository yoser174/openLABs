"""Command-line interface for ``infinity-test-recap``."""

from __future__ import annotations

import argparse
import logging
import sys
import traceback
from collections import Counter
from pathlib import Path
from typing import Sequence

import psycopg
import pyodbc
import structlog
from sqlalchemy import create_engine, text

from infinity_test_recap import __version__
from infinity_test_recap.config import (
    Settings,
    bundle_dir,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from infinity_test_recap.db.engines import create_openlab_engine
from infinity_test_recap.db.infinity_client import InfinityReadOnlyClient
from infinity_test_recap.db.infinity_recap_repo import InfinityRecapRepo
from infinity_test_recap.db.openlab_recap_repo import OpenLabRecapRepo
from infinity_test_recap.logging_setup import configure_logging
from infinity_test_recap.periods import (
    PeriodError,
    auto_periods,
    expand_period_range,
    parse_period,
)
from infinity_test_recap.workers.recap_worker import RecapWorker

MIGRATION_FILENAME = "0016_infinity_test_recap.sql"


def _default_migration_path() -> Path:
    candidates: list[Path] = [
        Path.cwd() / "migrations" / MIGRATION_FILENAME,
        Path.cwd() / "db" / "migrations" / MIGRATION_FILENAME,
        Path.cwd().parent.parent / "db" / "migrations" / MIGRATION_FILENAME,
    ]
    if is_frozen():
        exe_dir = Path(sys.executable).resolve().parent
        candidates.extend(
            [
                exe_dir / "migrations" / MIGRATION_FILENAME,
                exe_dir / MIGRATION_FILENAME,
            ]
        )
        meipass = bundle_dir()
        if meipass is not None:
            candidates.append(meipass / "migrations" / MIGRATION_FILENAME)

    file_parents = Path(__file__).resolve().parents
    if len(file_parents) > 4:
        candidates.append(file_parents[4] / "db" / "migrations" / MIGRATION_FILENAME)

    for path in candidates:
        if path.is_file():
            return path
    return candidates[-1]


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="infinity-test-recap",
        description=(
            "Nightly strictly read-only Cobas Infinity test-count recap "
            "per period into OpenLab PostgreSQL."
        ),
    )
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    parser.add_argument(
        "--env-file",
        type=Path,
        default=None,
        help="Path to .env config file (auto-detected from CWD or executable folder if omitted).",
    )

    subparsers = parser.add_subparsers(dest="command", required=True)

    p_check = subparsers.add_parser(
        "check",
        help="Verify runtime, drivers, migration SQL, and optional DB connectivity.",
    )
    p_check.add_argument(
        "--connect",
        action="store_true",
        help="Also test read-only Infinity and OpenLab PostgreSQL connectivity.",
    )

    p_init = subparsers.add_parser(
        "init-db",
        help=f"Apply PostgreSQL migration {MIGRATION_FILENAME} to OpenLab PostgreSQL.",
    )
    p_init.add_argument(
        "--migration-file",
        type=Path,
        default=None,
        help=f"Path to {MIGRATION_FILENAME} (auto-detected if omitted).",
    )

    p_recap = subparsers.add_parser(
        "recap",
        help="Aggregate Infinity test counts for one or more periods and merge into PostgreSQL.",
    )
    p_recap.add_argument(
        "--period",
        action="append",
        default=None,
        help="YYYYMM period; repeatable or comma-separated. 'auto' = last RCP_RECAP_PERIODS_AUTO months.",
    )
    p_recap.add_argument(
        "--backfill-from",
        default=None,
        help="First YYYYMM period for a historical backfill (requires --backfill-to).",
    )
    p_recap.add_argument(
        "--backfill-to",
        default=None,
        help="Last YYYYMM period for a historical backfill (inclusive).",
    )
    p_recap.add_argument(
        "--dry-run",
        action="store_true",
        help="Only query Infinity (read-only) and print a sample; no PostgreSQL changes.",
    )
    p_recap.add_argument(
        "--force-locked",
        action="store_true",
        help="Override protection and overwrite periods currently LOCKED in cprr_period_lock.",
    )

    subparsers.add_parser(
        "status",
        help="Show stored recap periods, row counts, totals, and last refresh time.",
    )
    subparsers.add_parser(
        "inspect-indexes",
        help="List Cobas Infinity indexes on recap source tables (read-only).",
    )
    p_explain = subparsers.add_parser(
        "explain",
        help="Show InterSystems Cache/IRIS EXPLAIN plan (or 1-day probe) for the first recap chunk.",
    )
    p_explain.add_argument(
        "--period",
        default=None,
        help="YYYYMM period to inspect (defaults to current month).",
    )
    return parser


def _resolve_periods(settings: Settings, args: argparse.Namespace) -> list[str]:
    if args.backfill_from or args.backfill_to:
        if not (args.backfill_from and args.backfill_to):
            raise PeriodError("--backfill-from and --backfill-to must be given together")
        return expand_period_range(args.backfill_from, args.backfill_to)

    raw_items: list[str] = args.period or ["auto"]
    periods: list[str] = []
    for item in raw_items:
        for token in item.split(","):
            token = token.strip()
            if not token:
                continue
            if token.lower() == "auto":
                periods.extend(auto_periods(settings.recap_periods_auto))
                continue
            parse_period(token)
            periods.append(token)
    return list(dict.fromkeys(periods))


def _configure_quiet_cli_logging() -> None:
    structlog.configure(
        wrapper_class=structlog.make_filtering_bound_logger(logging.WARNING),
        cache_logger_on_first_use=False,
    )


def _cmd_init_db(settings: Settings, migration_file: Path | None) -> int:
    sql_path = migration_file or _default_migration_path()
    if not sql_path.is_file():
        print(f"ERROR: Migration file not found: {sql_path}")
        return 1

    engine = create_openlab_engine(settings)
    repo = OpenLabRecapRepo(engine, schema=settings.openlab_schema)
    try:
        repo.init_schema(sql_path)
    finally:
        engine.dispose()

    print(
        f"OK: Applied {sql_path} to OpenLab PostgreSQL "
        f"({settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db})."
    )
    return 0


def _print_dry_run_sample(rows: Sequence[object]) -> None:
    sample = sorted(rows, key=lambda r: r.jum, reverse=True)[:5]  # type: ignore[attr-defined]
    if not sample:
        print("    (no rows for this period)")
        return
    print("    sample (top 5 by jum):")
    for row in sample:
        inst_lbl = row.instrument_name or row.instrument_id or "Manual"
        wu_lbl = row.work_unit or "-"
        print(
            f"      {row.ext_sample_id or '-'} | {row.r_order_tests} | "
            f"{row.test_name or '-'} | {inst_lbl} | wu={wu_lbl} | jum={row.jum}"
        )


def _cmd_recap(settings: Settings, args: argparse.Namespace) -> int:
    periods = _resolve_periods(settings, args)
    if not periods:
        print("ERROR: No periods resolved")
        return 1

    infinity_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    infinity_repo = InfinityRecapRepo(infinity_client, settings)
    openlab_engine = None
    openlab_repo = None
    if not args.dry_run:
        openlab_engine = create_openlab_engine(settings)
        openlab_repo = OpenLabRecapRepo(openlab_engine, schema=settings.openlab_schema)

    if getattr(args, "force_locked", False):
        settings.recap_force_locked = True
    worker = RecapWorker(settings, infinity_repo, openlab_repo)
    inst_label = ", ".join(settings.parsed_instrument_ids()) or "ALL"
    print(f"Recap periods  : {', '.join(periods)} (dry_run={args.dry_run})")
    print(f"Infinity       : {settings.infinity_target_summary()}")
    print(
        f"Instruments    : {inst_label} "
        f"| validated_only={settings.recap_count_validated_only} "
        f"| chunk_days={settings.recap_chunk_days} "
        f"| noindex_hints={settings.infinity_noindex_hints}"
    )
    if settings.parsed_instrument_ids():
        print(
            f"WARNING        : RCP_RECAP_INSTRUMENT_IDS membatasi alat ke [{inst_label}]! "
            "Kosongkan di .env untuk menarik SEMUA instrumen."
        )
    try:
        for periode in periods:
            stats = worker.run_period(periode, dry_run=args.dry_run)
            if args.dry_run:
                _print_dry_run_sample(worker.last_rows)
            print(
                f"  - {stats.periode}: fetched={stats.fetched} skipped={stats.skipped} "
                f"inserted={stats.inserted} updated={stats.updated} deleted={stats.deleted} "
                f"elapsed={stats.elapsed_ms / 1000.0:.2f}s"
            )
            inst_counts = Counter(
                (r.instrument_name or r.instrument_id or "Manual / Tanpa Alat")
                for r in worker.last_rows
            )
            summary = ", ".join(f"{name}={cnt}" for name, cnt in inst_counts.most_common(10))
            extra = f" (+{len(inst_counts) - 10} alat lain)" if len(inst_counts) > 10 else ""
            print(f"    instruments ({len(inst_counts)}): {summary or '(none)'}{extra}")
    finally:
        infinity_client.close()
        if openlab_engine is not None:
            openlab_engine.dispose()
    return 0


def _cmd_status(settings: Settings) -> int:
    engine = create_openlab_engine(settings)
    repo = OpenLabRecapRepo(engine, schema=settings.openlab_schema)
    try:
        periods = repo.list_periods()
    finally:
        engine.dispose()

    print(f"=== Recap periods ({settings.openlab_schema}.infinity_test_recap) ===")
    if not periods:
        print("  (empty)")
        return 0
    for periode, row_count, total_jum, refreshed_at in periods:
        print(
            f"  - {periode}: rows={row_count} total_jum={total_jum} "
            f"refreshed_at={refreshed_at}"
        )
    return 0


def _cmd_check(
    settings: Settings,
    env_file: Path,
    *,
    test_connect: bool,
    base_dir: Path,
) -> int:
    ok = True
    sql_path = _default_migration_path()
    sql_exists = sql_path.is_file()
    if not sql_exists:
        ok = False

    print("=== infinity-test-recap Runtime Check ===")
    print(f"python         : {sys.version.split()[0]} (frozen={is_frozen()})")
    print(f"env_file       : {env_file} ({'exists' if env_file.is_file() else 'missing'})")
    print(f"log_dir        : {settings.resolved_log_dir(base_dir)}")
    print(f"migration_sql  : {sql_path} ({'exists' if sql_exists else 'missing'})")
    print(f"infinity_target: {settings.infinity_target_summary()}")
    print(
        f"openlab_target : {settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db} "
        f"(schema={settings.openlab_schema})"
    )
    inst_label = ", ".join(settings.parsed_instrument_ids()) or "ALL"
    print(f"instruments    : {inst_label}")
    if settings.parsed_instrument_ids():
        print(
            f"WARNING        : RCP_RECAP_INSTRUMENT_IDS membatasi alat ke [{inst_label}]! "
            "Kosongkan di .env untuk menarik SEMUA instrumen."
        )
    print(
        f"recap_scope    : auto_periods={settings.recap_periods_auto} "
        f"chunk_days={settings.recap_chunk_days} "
        f"export_host_config={settings.recap_export_host_config_id} "
        f"validated_only={settings.recap_count_validated_only} "
        f"query_timeout={settings.infinity_query_timeout_sec}s "
        f"nolock={settings.infinity_nolock} "
        f"noindex_hints={settings.infinity_noindex_hints}"
    )

    pq_impl = getattr(psycopg.pq, "__impl__", "unknown")
    pq_ok = pq_impl == "binary"
    if not pq_ok:
        ok = False
    print(f"psycopg_impl   : {pq_impl} ({'OK' if pq_ok else 'EXPECTED binary'})")

    try:
        eng = create_engine("postgresql+psycopg://u:p@127.0.0.1:5432/db")
        eng.dispose()
        print("dialect.postgresql+psycopg: OK")
    except Exception as exc:
        ok = False
        print(f"dialect.postgresql+psycopg: FAIL ({exc})")

    print(f"pyodbc_version : {pyodbc.version} (OK)")

    if test_connect:
        openlab_engine = create_openlab_engine(settings)
        try:
            with openlab_engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            print("connect.openlab: OK")
        except Exception as exc:
            ok = False
            print(f"connect.openlab: FAIL ({exc})")
        finally:
            openlab_engine.dispose()

        inf_client = InfinityReadOnlyClient(
            settings.resolved_infinity_connection_string(),
            connect_timeout_sec=settings.infinity_connect_timeout_sec,
            query_timeout_sec=settings.infinity_query_timeout_sec,
            param_mode=settings.infinity_param_mode,
        )
        try:
            inf_client.ping()
            print("connect.infinity (READ-ONLY): OK")
        except Exception as exc:
            ok = False
            print(f"connect.infinity (READ-ONLY): FAIL ({exc})")
        finally:
            inf_client.close()

    return 0 if ok else 1


def _cmd_inspect_indexes(settings: Settings) -> int:
    inf_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    repo = InfinityRecapRepo(inf_client, settings)
    try:
        indexes = repo.inspect_indexes()
    finally:
        inf_client.close()

    print("=== Infinity Recap Source Indexes (READ-ONLY) ===")
    if not indexes:
        print("  (no index metadata returned)")
        return 0
    for idx in indexes:
        uniq = "?" if idx.is_unique is None else ("UNIQUE" if idx.is_unique else "NON-UNIQUE")
        print(f"  - {idx.table_name}.{idx.index_name}: ({idx.columns}) [{uniq}]")
    return 0


def _cmd_explain(settings: Settings, period: str | None) -> int:
    target_period = period or auto_periods(1)[0]
    parse_period(target_period)

    inf_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    repo = InfinityRecapRepo(inf_client, settings)
    try:
        result = repo.explain_period_query(target_period)
    finally:
        inf_client.close()

    print(f"=== Infinity Recap Query Plan (periode={target_period}, chunk_days={settings.recap_chunk_days}) ===")
    print("SQL:")
    print(result.select_sql.strip())
    if result.plan_text is not None:
        print("\nEXPLAIN Plan:")
        print(result.plan_text)
    else:
        print(f"\nEXPLAIN failed ({result.explain_error}); 1-day read-only probe:")
        print(
            f"  rows={result.probe_rows} elapsed={((result.probe_elapsed_ms or 0.0) / 1000.0):.2f}s"
        )
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint."""
    parser = _build_parser()
    args = parser.parse_args(argv)
    env_file = resolve_env_file(args.env_file)
    if args.env_file is not None and not env_file.is_file():
        print(f"ERROR: Env file not found: {env_file}")
        return 1

    settings = Settings(_env_file=env_file if env_file.is_file() else None)
    base_dir = env_file.resolve().parent if env_file.is_file() else runtime_base_dir()

    try:
        if args.command == "check":
            _configure_quiet_cli_logging()
            return _cmd_check(
                settings,
                env_file,
                test_connect=args.connect,
                base_dir=base_dir,
            )
        if args.command == "init-db":
            _configure_quiet_cli_logging()
            return _cmd_init_db(settings, args.migration_file)
        if args.command == "recap":
            configure_logging(settings, base_dir=base_dir)
            return _cmd_recap(settings, args)
        if args.command == "status":
            _configure_quiet_cli_logging()
            return _cmd_status(settings)
        if args.command == "inspect-indexes":
            _configure_quiet_cli_logging()
            return _cmd_inspect_indexes(settings)
        if args.command == "explain":
            _configure_quiet_cli_logging()
            return _cmd_explain(settings, args.period)
    except PeriodError as exc:
        print(f"ERROR: {exc}")
        return 2
    except Exception as exc:
        traceback.print_exc()
        print(f"ERROR: {exc}")
        return 1

    parser.print_help()
    return 1
