"""Unified command-line interface for ``infinity-results``."""

from __future__ import annotations

import argparse
import logging
import sys
from datetime import datetime
from pathlib import Path
from typing import Sequence

import psycopg
import pyodbc
import structlog
from sqlalchemy import create_engine, text

from infinity_results import __version__
from infinity_results.config import (
    Settings,
    bundle_dir,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from infinity_results.db.engines import create_openlab_engine
from infinity_results.db.infinity_client import InfinityReadOnlyClient
from infinity_results.db.infinity_repo import InfinityRepo
from infinity_results.db.openlab_repo import OpenLabResultRepo
from infinity_results.logging_setup import configure_logging
from infinity_results.workers.result_worker import ResultSyncWorker
from infinity_results.workers.runner import DaemonRunner

MIGRATION_FILENAME = "0014_infinity_results.sql"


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
        prog="infinity-results",
        description="High-performance strictly read-only Cobas Infinity -> OpenLab PostgreSQL results bridge.",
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
        help="Verify runtime, drivers (pyodbc + psycopg binary), migration SQL, and optional DB connectivity.",
    )
    p_check.add_argument(
        "--connect",
        action="store_true",
        help="Also test read-only SQL connectivity (SELECT 1) to Cobas Infinity and OpenLab PostgreSQL.",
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

    subparsers.add_parser(
        "inspect-indexes",
        help="Inspect Cobas Infinity table indexes (read-only) to verify seek performance.",
    )

    p_explain = subparsers.add_parser(
        "explain",
        help="Inspect Cobas Infinity optimizer query plan (EXPLAIN SELECT) for the hot poll query.",
    )
    p_explain.add_argument(
        "--watermark",
        dest="watermark_ts",
        default=None,
        help="Optional ISO-8601 anchor timestamp (defaults to INF_INITIAL_WATERMARK).",
    )

    p_run = subparsers.add_parser(
        "run",
        help="Run the continuous results bridge daemon (or one cycle with --once).",
    )
    p_run.add_argument(
        "--once",
        action="store_true",
        help="Execute one polling cycle and exit.",
    )

    p_sample = subparsers.add_parser(
        "sync-sample",
        help="Fetch, transform, and optionally upsert results for a single SampleID.",
    )
    p_sample.add_argument(
        "sample_id",
        help="Cobas Infinity SampleID / OpenLab nomor pendaftaran.",
    )
    p_sample.add_argument(
        "--dry-run",
        action="store_true",
        help="Print transformed rows without writing to OpenLab PostgreSQL.",
    )

    p_backfill = subparsers.add_parser(
        "backfill",
        help="Sync historical results from Infinity within a TS_TSDateTime window.",
    )
    p_backfill.add_argument(
        "--from",
        dest="from_ts",
        required=True,
        help="Start timestamp ISO-8601 (e.g. 2026-11-24T00:00:00).",
    )
    p_backfill.add_argument(
        "--to",
        dest="to_ts",
        default=None,
        help="Optional end timestamp ISO-8601 (e.g. 2026-11-24T23:59:59).",
    )
    p_backfill.add_argument(
        "--dry-run",
        action="store_true",
        help="Run read-only fetch and transform without writing to OpenLab PostgreSQL.",
    )

    subparsers.add_parser(
        "status",
        help="Show current watermarks and sync counters in lis.infinity_results_state.",
    )

    return parser


def _cmd_init_db(settings: Settings, migration_file: Path | None) -> int:
    sql_path = migration_file or _default_migration_path()
    if not sql_path.is_file():
        print(f"ERROR: Migration file not found: {sql_path}")
        return 1

    engine = create_openlab_engine(settings)
    repo = OpenLabResultRepo(engine, schema=settings.openlab_schema)
    try:
        repo.init_schema(sql_path)
    finally:
        engine.dispose()

    print(
        f"OK: Applied {sql_path} to OpenLab PostgreSQL "
        f"({settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db})."
    )
    return 0


def _cmd_inspect_indexes(settings: Settings) -> int:
    client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    repo = InfinityRepo(client, settings)
    try:
        indexes = repo.inspect_indexes()
    finally:
        client.close()

    print(f"=== Cobas Infinity Indexes ({settings.infinity_target_summary()}) ===")
    if not indexes:
        print("  (no index metadata returned)")
        return 0

    for idx in indexes:
        uniq = "?" if idx.is_unique is None else ("UNIQUE" if idx.is_unique else "NON-UNIQUE")
        print(f"  - {idx.table_name}.{idx.index_name} [{uniq}]: ({idx.columns})")
    return 0


def _configure_quiet_cli_logging() -> None:
    """Suppress verbose DEBUG/INFO structlog chatter during utility CLI commands."""
    structlog.configure(
        wrapper_class=structlog.make_filtering_bound_logger(logging.WARNING),
        cache_logger_on_first_use=False,
    )


def _cmd_explain(settings: Settings, *, watermark_ts: str | None) -> int:
    try:
        anchor_ts = (
            datetime.fromisoformat(watermark_ts)
            if watermark_ts
            else settings.initial_watermark
        )
    except ValueError as exc:
        print(f"ERROR: Invalid ISO-8601 timestamp: {exc}")
        return 1

    client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    repo = InfinityRepo(client, settings)
    try:
        result = repo.explain_hot_query(anchor_ts)
    finally:
        client.close()

    print("=== Hot Poll SQL ===")
    print(result.select_sql)
    if result.plan_text is not None:
        print("\n=== Cobas Infinity Query Plan (EXPLAIN) ===")
        print(result.plan_text or "(empty)")
    else:
        print("\n=== Cobas Infinity Live Read-Only Probe (TOP 5) ===")
        print("note          : EXPLAIN via ODBC is not supported by this Cache version")
        print(f"probe_status  : OK")
        print(f"probe_elapsed : {result.probe_elapsed_ms:.1f} ms")
        print(f"probe_rows    : {result.probe_rows}")
        print("tip           : Paste the Hot Poll SQL above into Cache Management Portal -> Show Plan if needed.")
    return 0


def _cmd_run(settings: Settings, *, once: bool) -> int:
    runner = DaemonRunner(settings)
    runner.run(once=once)
    return 0


def _cmd_sync_sample(settings: Settings, sample_id: str, *, dry_run: bool) -> int:
    openlab_engine = create_openlab_engine(settings)
    openlab_repo = OpenLabResultRepo(openlab_engine, schema=settings.openlab_schema)
    infinity_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    infinity_repo = InfinityRepo(infinity_client, settings)
    worker = ResultSyncWorker(settings, infinity_repo, openlab_repo)

    try:
        stats, rows = worker.sync_sample(sample_id, dry_run=dry_run)
    finally:
        infinity_client.close()
        openlab_engine.dispose()

    print(
        f"Sample {sample_id!r}: fetched={stats.fetched}, matched_catalog={stats.matched_catalog}, "
        f"skipped_catalog={stats.skipped_catalog}, skipped_demographic={stats.skipped_demographic}, "
        f"transformed={stats.transformed}, inserted={stats.inserted}, updated={stats.updated}"
    )
    for row in rows:
        print(
            f"  - [{row.test_cd}] {row.test_nm}: {row.result_value!r} {row.unit} "
            f"flag={row.flag!r} ref={row.ref_range!r} method={row.method!r} dr={row.nama_dokter!r}"
        )
    if dry_run:
        print("DRY RUN: No OpenLab PostgreSQL changes written.")
    return 0


def _cmd_backfill(
    settings: Settings,
    *,
    from_ts: str,
    to_ts: str | None,
    dry_run: bool,
) -> int:
    try:
        start_dt = datetime.fromisoformat(from_ts)
        end_dt = datetime.fromisoformat(to_ts) if to_ts else None
    except ValueError as exc:
        print(f"ERROR: Invalid ISO-8601 timestamp: {exc}")
        return 1

    openlab_engine = create_openlab_engine(settings)
    openlab_repo = OpenLabResultRepo(openlab_engine, schema=settings.openlab_schema)
    infinity_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    infinity_repo = InfinityRepo(infinity_client, settings)
    worker = ResultSyncWorker(settings, infinity_repo, openlab_repo)

    try:
        stats = worker.backfill(start_dt, end_dt, dry_run=dry_run)
    finally:
        infinity_client.close()
        openlab_engine.dispose()

    print(
        f"Backfill complete (dry_run={dry_run}): fetched={stats.fetched}, "
        f"transformed={stats.transformed}, inserted={stats.inserted}, updated={stats.updated}, "
        f"skipped_catalog={stats.skipped_catalog}, skipped_demographic={stats.skipped_demographic}"
    )
    return 0


def _cmd_status(settings: Settings) -> int:
    engine = create_openlab_engine(settings)
    repo = OpenLabResultRepo(engine, schema=settings.openlab_schema)
    try:
        states = repo.list_states()
    finally:
        engine.dispose()

    print(f"=== Watermarks ({settings.openlab_schema}.infinity_results_state) ===")
    if not states:
        print("  (empty)")
        return 0

    for st in states:
        print(
            f"  - {st.stream_name}: watermark_ts={st.watermark_ts} watermark_id={st.watermark_id} "
            f"val_date={st.watermark_val_date} val_sec={st.watermark_val_sec} "
            f"total_synced={st.rows_synced_total} last_batch={st.last_batch_rows} "
            f"last_error={st.last_error!r} updated_at={st.updated_at}"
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
    py_ver = sys.version.split()[0]
    frozen_flag = is_frozen()
    log_dir = settings.resolved_log_dir(base_dir)
    sql_path = _default_migration_path()
    sql_exists = sql_path.is_file()
    if not sql_exists:
        ok = False

    print("=== infinity-results Runtime Check ===")
    print(f"python         : {py_ver} (frozen={frozen_flag})")
    print(f"env_file       : {env_file} ({'exists' if env_file.is_file() else 'missing'})")
    print(f"log_dir        : {log_dir}")
    print(f"migration_sql  : {sql_path} ({'exists' if sql_exists else 'missing'})")
    print(f"infinity_target: {settings.infinity_target_summary()}")
    print(
        f"openlab_target : {settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db} "
        f"(schema={settings.openlab_schema})"
    )
    print(
        f"cursor_mode    : {settings.cursor_mode} (nolock={settings.infinity_nolock}, "
        f"prefixes={settings.parsed_sample_id_prefixes() or 'ALL'}, report_id={settings.report_id})"
    )
    if settings.index_date_column != "none":
        bound_desc = f"{settings.index_date_column} >= wm - {settings.index_lookback_days}d"
        if settings.index_window_days > 0:
            bound_desc += f" (cap +{settings.index_window_days}d)"
    else:
        bound_desc = "disabled"
    print(
        f"index_bound    : {bound_desc}, noindex_hints={settings.infinity_noindex_hints}, "
        f"ts_format={settings.infinity_ts_format}"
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


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint."""
    parser = _build_parser()
    args = parser.parse_args(argv)
    env_file = resolve_env_file(args.env_file)
    if args.env_file is not None and not env_file.is_file():
        print(f"ERROR: Env file not found: {env_file}")
        return 1

    settings = Settings(_env_file=env_file if env_file.is_file() else None)
    log_base_dir = env_file.resolve().parent if env_file.is_file() else runtime_base_dir()

    if args.command == "check":
        _configure_quiet_cli_logging()
        return _cmd_check(
            settings,
            env_file,
            test_connect=args.connect,
            base_dir=log_base_dir,
        )
    if args.command == "init-db":
        _configure_quiet_cli_logging()
        return _cmd_init_db(settings, args.migration_file)
    if args.command == "inspect-indexes":
        _configure_quiet_cli_logging()
        return _cmd_inspect_indexes(settings)
    if args.command == "explain":
        _configure_quiet_cli_logging()
        return _cmd_explain(settings, watermark_ts=args.watermark_ts)
    if args.command == "run":
        configure_logging(settings, base_dir=log_base_dir)
        return _cmd_run(settings, once=args.once)
    if args.command == "sync-sample":
        configure_logging(settings, base_dir=log_base_dir)
        return _cmd_sync_sample(settings, args.sample_id, dry_run=args.dry_run)
    if args.command == "backfill":
        configure_logging(settings, base_dir=log_base_dir)
        return _cmd_backfill(
            settings,
            from_ts=args.from_ts,
            to_ts=args.to_ts,
            dry_run=args.dry_run,
        )
    if args.command == "status":
        _configure_quiet_cli_logging()
        return _cmd_status(settings)

    parser.print_help()
    return 1
