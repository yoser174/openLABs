"""Command-line interface for ``kinerja-dokter-pk``."""

from __future__ import annotations

import argparse
import logging
import sys
import traceback
from collections.abc import Sequence
from datetime import datetime, timedelta
from pathlib import Path

import psycopg
import pyodbc
import structlog

from kinerja_dokter_pk import __version__
from kinerja_dokter_pk.config import (
    Settings,
    bundle_dir,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from kinerja_dokter_pk.db.engines import create_pg_engine
from kinerja_dokter_pk.db.infinity_client import InfinityReadOnlyClient
from kinerja_dokter_pk.db.infinity_repo import (
    InfinityDoctorValidationRepo,
    InfinityMicroValidationRepo,
)
from kinerja_dokter_pk.db.openlab_repo import OpenLabKinerjaRepo
from kinerja_dokter_pk.db.simrs_repo import SimrsOrderRepo
from kinerja_dokter_pk.logging_setup import configure_logging
from kinerja_dokter_pk.workers.sync_worker import (
    KinerjaDokterSyncWorker,
    parse_end_bound,
    parse_watermark_value,
)
from kinerja_dokter_pk.verify_gap import measure_gap

MIGRATION_FILENAME = "0030_kinerja_dokter_pk_sync.sql"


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


def _configure_quiet_cli_logging() -> None:
    structlog.configure(
        wrapper_class=structlog.make_filtering_bound_logger(logging.WARNING),
        cache_logger_on_first_use=False,
    )


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="kinerja-dokter-pk",
        description="High-performance Cobas Infinity -> OpenLab PostgreSQL (lis.tlyn_hsl_lab) doctor sync.",
    )
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    parser.add_argument(
        "--env-file",
        type=Path,
        default=None,
        help="Path to .env config file (auto-detected if omitted).",
    )

    subparsers = parser.add_subparsers(dest="command", required=True)

    p_check = subparsers.add_parser("check", help="Check runtime drivers, migration, and connectivity.")
    p_check.add_argument("--connect", action="store_true", help="Test live DB connections.")

    p_init = subparsers.add_parser("init-db", help=f"Apply {MIGRATION_FILENAME} to OpenLab PG.")
    p_init.add_argument("--migration-file", type=Path, default=None)

    p_run = subparsers.add_parser("run", help="Run Kinerja Dokter PK sync worker.")
    p_run.add_argument("--once", action="store_true", help="Run a single delta cycle and exit.")
    p_run.add_argument("--drain", action="store_true", help="Drain all pending batches up to now and exit.")

    p_bf = subparsers.add_parser(
        "backfill",
        help="Backfill historical doctor validation data (default: Jan 1 this year -> now).",
    )
    p_bf.add_argument(
        "--from",
        dest="from_ts",
        default="ytd",
        help="Start timestamp/date or 'ytd' for Jan 1 of current year (default: ytd).",
    )
    p_bf.add_argument(
        "--to",
        dest="to_ts",
        default=None,
        help="Optional end date/timestamp (default: now / latest day).",
    )
    p_bf.add_argument(
        "--resume",
        action="store_true",
        help="Resume from current persisted watermark instead of resetting to --from.",
    )

    subparsers.add_parser("status", help="Show persisted watermark & sync counters.")

    p_wm = subparsers.add_parser(
        "set-watermark",
        help="Set checkpoint watermark explicitly (e.g., from legacy ini ts_datetime).",
    )
    p_wm.add_argument("--ts", required=True, help="Timestamp as YYYYMMDDHHMMSS or ISO format.")
    p_wm.add_argument("--id", type=int, default=0, help="Optional tiebreaker result ID (default: 0).")

    p_vg = subparsers.add_parser(
        "verify-gap",
        help="Read-only Infinity measurement of the monthly glukometer gap vs tlyn_hsl_lab.",
    )
    p_vg.add_argument("--month", default="2026-11", help="Month to measure, YYYY-MM (default 2026-11).")
    p_vg.add_argument("--test", type=int, default=1997, help="ExtTestID for glukometer (default 1997).")
    p_vg.add_argument("--limit", type=int, default=100_000, help="Max result rows to pull for the focus test.")
    p_vg.add_argument("--excel-total", type=int, default=14497, help="Reference total from Excel for --test.")
    p_vg.add_argument("--db-total", type=int, default=13192, help="Reference total currently in tlyn_hsl_lab for --test.")
    p_vg.add_argument(
        "--all-tests",
        action="store_true",
        help="Also reconcile every ExtTestID for the month (Infinity vs tlyn) and split the gap.",
    )

    return parser


def _make_repos(settings: Settings):
    inf_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    inf_repo = InfinityDoctorValidationRepo(inf_client, settings)
    micro_repo = InfinityMicroValidationRepo(inf_client, settings) if settings.mk_enabled else None
    simrs_engine = None
    simrs_repo = None
    if settings.uses_simrs_db():
        simrs_engine = create_pg_engine(
            settings.resolved_simrs_db_url(),
            prepare_threshold=settings.pg_prepare_threshold,
        )
        simrs_repo = SimrsOrderRepo(simrs_engine, schema=settings.simrs_schema)
    openlab_engine = create_pg_engine(
        settings.resolved_openlab_db_url(),
        prepare_threshold=settings.pg_prepare_threshold,
    )
    openlab_repo = OpenLabKinerjaRepo(openlab_engine, schema=settings.openlab_schema)
    return inf_client, inf_repo, micro_repo, simrs_engine, simrs_repo, openlab_engine, openlab_repo


def _build_worker(
    settings: Settings,
    inf_repo: InfinityDoctorValidationRepo,
    micro_repo: InfinityMicroValidationRepo | None,
    simrs_repo: SimrsOrderRepo | None,
    openlab_repo: OpenLabKinerjaRepo,
) -> KinerjaDokterSyncWorker:
    additional = []
    if micro_repo is not None:
        additional.append((micro_repo, settings.mk_stream_name, settings.mk_initial_watermark))
    return KinerjaDokterSyncWorker(
        infinity_repo=inf_repo,
        simrs_repo=simrs_repo,
        openlab_repo=openlab_repo,
        settings=settings,
        additional_streams=additional,
    )


def _cmd_check(settings: Settings, env_file: Path, *, test_connect: bool, base_dir: Path) -> int:
    print(f"kinerja-dokter-pk v{__version__}")
    print(f"Base dir  : {base_dir}")
    print(f"Env file  : {env_file} (exists={env_file.is_file()})")
    print(f"Order src : {settings.effective_order_source()} (simrs_enabled={settings.simrs_enabled})")
    print(
        f"Schedule  : {settings.schedule_mode} "
        f"(time={settings.schedule_time}, run_on_start={settings.run_on_start})"
    )
    init_wm = parse_watermark_value(settings.initial_watermark).isoformat(sep=" ")
    print(f"Init WM   : {settings.initial_watermark} -> {init_wm}")
    if settings.mk_enabled:
        mk_wm = parse_watermark_value(settings.mk_initial_watermark).isoformat(sep=" ")
        print(f"MK stream : {settings.mk_stream_name} (init {settings.mk_initial_watermark} -> {mk_wm})")
    else:
        print("MK stream : disabled (set KDP_MK_ENABLED=true after verifying the query)")
    print(f"pyodbc    : {pyodbc.version}")
    print(f"psycopg   : {psycopg.__version__}")
    mig = _default_migration_path()
    print(f"Migration : {mig} (exists={mig.is_file()})")

    if not test_connect:
        return 0

    inf_client, _, micro_repo, simrs_engine, simrs_repo, openlab_engine, openlab_repo = _make_repos(settings)
    try:
        print(f"Infinity (read-only): {'OK' if inf_client.ping() else 'FAIL'}")
        if micro_repo is not None:
            try:
                probe = micro_repo.fetch_delta(datetime.now() - timedelta(days=1), 0, 5)
                print(f"MK query            : OK (probe rows={len(probe)})")
            except Exception as exc:
                print(f"MK query            : FAIL ({exc})")
        if simrs_repo is not None:
            print(f"SIMRS PG ({settings.simrs_db}): {'OK' if simrs_repo.ping() else 'FAIL'}")
        else:
            print("SIMRS PG  : disabled (using OpenLab worklist_header + worklist_tindakan)")
        ol_ok = openlab_repo.ping()
        print(f"OpenLab PG ({settings.openlab_db}): {'OK' if ol_ok else 'FAIL'}")
        if ol_ok:
            wl_ok = openlab_repo.check_worklist_tables()
            print(f"Worklist tables     : {'OK' if wl_ok else 'FAIL'}")
    finally:
        inf_client.close()
        if simrs_engine is not None:
            simrs_engine.dispose()
        openlab_engine.dispose()
    return 0


def _cmd_init_db(settings: Settings, migration_file: Path | None) -> int:
    sql_path = migration_file or _default_migration_path()
    if not sql_path.is_file():
        print(f"ERROR: Migration file not found: {sql_path}")
        return 1
    engine = create_pg_engine(settings.resolved_openlab_db_url())
    try:
        OpenLabKinerjaRepo(engine, schema=settings.openlab_schema).init_schema(sql_path)
    finally:
        engine.dispose()
    print(f"Applied migration: {sql_path}")
    return 0


def _print_state(state) -> None:
    print(f"Stream            : {state.stream_name}")
    print(f"Watermark TS      : {state.watermark_ts.isoformat(sep=' ')}")
    print(f"Watermark ID      : {state.watermark_id}")
    print(f"Rows Synced Total : {state.rows_synced_total}")
    print(f"Last Batch Rows   : {state.last_batch_rows}")
    print(f"Last Skipped SIMRS: {state.last_skipped_simrs}")
    if state.last_error:
        print(f"Last Error        : {state.last_error}")


def _cmd_status(settings: Settings) -> int:
    engine = create_pg_engine(settings.resolved_openlab_db_url())
    try:
        repo = OpenLabKinerjaRepo(engine, schema=settings.openlab_schema)
        stream_names = [settings.stream_name]
        if settings.mk_enabled:
            stream_names.append(settings.mk_stream_name)
        states = [(name, repo.get_state(name)) for name in stream_names]
    finally:
        engine.dispose()

    for idx, (name, state) in enumerate(states):
        if idx:
            print()
        if state is None:
            print(f"Stream '{name}' has no persisted state yet.")
            continue
        _print_state(state)
    return 0


def _cmd_set_watermark(settings: Settings, ts_raw: str, result_id: int) -> int:
    wm_ts = parse_watermark_value(ts_raw)
    engine = create_pg_engine(settings.resolved_openlab_db_url())
    try:
        OpenLabKinerjaRepo(engine, schema=settings.openlab_schema).set_watermark(
            settings.stream_name,
            wm_ts,
            result_id,
        )
    finally:
        engine.dispose()
    print(
        f"Updated stream '{settings.stream_name}' watermark to "
        f"{wm_ts.isoformat(sep=' ')} (id={result_id})."
    )
    return 0


def _cmd_run(settings: Settings, *, once: bool, drain: bool) -> int:
    inf_client, inf_repo, micro_repo, simrs_engine, simrs_repo, openlab_engine, openlab_repo = (
        _make_repos(settings)
    )
    worker = _build_worker(settings, inf_repo, micro_repo, simrs_repo, openlab_repo)
    try:
        if once:
            summary = worker.run_once()
            print(
                f"fetched={summary.fetched_raw} qualified={summary.qualified_rows} "
                f"order_matched={summary.simrs_matched} order_skipped={summary.simrs_skipped} "
                f"upserted={summary.upserted_rows} watermark={summary.next_watermark_ts.isoformat(sep=' ')} "
                f"(id={summary.next_watermark_id}) elapsed_ms={summary.elapsed_ms}"
            )
            return 0
        if drain:
            dsum = worker.drain()
            print(
                f"batches={dsum.batches} fetched={dsum.fetched_raw} qualified={dsum.qualified_rows} "
                f"order_matched={dsum.simrs_matched} order_skipped={dsum.simrs_skipped} "
                f"upserted={dsum.upserted_rows} watermark={dsum.next_watermark_ts.isoformat(sep=' ')} "
                f"(id={dsum.next_watermark_id}) elapsed_ms={dsum.elapsed_ms}"
            )
            return 0
        return worker.run_forever()
    finally:
        inf_client.close()
        if simrs_engine is not None:
            simrs_engine.dispose()
        openlab_engine.dispose()


def _cmd_backfill(
    settings: Settings,
    *,
    from_raw: str,
    to_raw: str | None,
    resume: bool,
) -> int:
    from_dt = parse_watermark_value(from_raw)
    to_dt = parse_end_bound(to_raw) if to_raw else None
    if to_dt is not None and to_dt < from_dt:
        print(
            f"ERROR: --to ({to_dt.isoformat(sep=' ')}) cannot be earlier than "
            f"--from ({from_dt.isoformat(sep=' ')})."
        )
        return 1

    inf_client, inf_repo, micro_repo, simrs_engine, simrs_repo, openlab_engine, openlab_repo = (
        _make_repos(settings)
    )
    worker = _build_worker(settings, inf_repo, micro_repo, simrs_repo, openlab_repo)
    stream_names = [settings.stream_name]
    if micro_repo is not None:
        stream_names.append(settings.mk_stream_name)
    to_label = to_dt.isoformat(sep=" ") if to_dt else "now"
    try:
        for name in stream_names:
            if resume:
                state = openlab_repo.get_or_init_state(name, from_dt)
                print(
                    f"[{name}] Resuming backfill from watermark="
                    f"{state.watermark_ts.isoformat(sep=' ')} (id={state.watermark_id}) "
                    f"to={to_label}"
                )
            else:
                openlab_repo.set_watermark(name, from_dt, 0)
                print(f"[{name}] Starting backfill from={from_dt.isoformat(sep=' ')} to={to_label}")

            def _on_batch(batch_num: int, summary, _name: str = name) -> None:
                print(
                    f"[{_name} batch {batch_num}] fetched={summary.fetched_raw} "
                    f"qualified={summary.qualified_rows} matched={summary.simrs_matched} "
                    f"upserted={summary.upserted_rows} "
                    f"watermark={summary.next_watermark_ts.isoformat(sep=' ')} "
                    f"({summary.elapsed_ms}ms)"
                )

            dsum = worker.drain_stream(name, until_ts=to_dt, progress_callback=_on_batch)
            print(
                f"[{name}] DONE batches={dsum.batches} fetched={dsum.fetched_raw} "
                f"qualified={dsum.qualified_rows} order_matched={dsum.simrs_matched} "
                f"order_skipped={dsum.simrs_skipped} upserted={dsum.upserted_rows} "
                f"watermark={dsum.next_watermark_ts.isoformat(sep=' ')} "
                f"(id={dsum.next_watermark_id}) elapsed_ms={dsum.elapsed_ms}"
            )
        return 0
    finally:
        inf_client.close()
        if simrs_engine is not None:
            simrs_engine.dispose()
        openlab_engine.dispose()


def main(argv: Sequence[str] | None = None) -> int:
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
            return _cmd_check(settings, env_file, test_connect=args.connect, base_dir=base_dir)
        if args.command == "init-db":
            _configure_quiet_cli_logging()
            return _cmd_init_db(settings, args.migration_file)
        if args.command == "status":
            _configure_quiet_cli_logging()
            return _cmd_status(settings)
        if args.command == "set-watermark":
            _configure_quiet_cli_logging()
            return _cmd_set_watermark(settings, args.ts, args.id)
        if args.command == "verify-gap":
            _configure_quiet_cli_logging()
            return measure_gap(
                settings,
                month=args.month,
                test_id=args.test,
                limit=args.limit,
                excel_total=args.excel_total,
                db_total=args.db_total,
                all_tests=bool(args.all_tests),
            )
        if args.command == "run":
            configure_logging(settings, base_dir=base_dir)
            return _cmd_run(settings, once=bool(args.once), drain=bool(args.drain))
        if args.command == "backfill":
            configure_logging(settings, base_dir=base_dir)
            return _cmd_backfill(
                settings,
                from_raw=args.from_ts,
                to_raw=args.to_ts,
                resume=bool(args.resume),
            )
    except Exception as exc:
        traceback.print_exc()
        print(f"ERROR: {exc}")
        return 1

    parser.print_help()
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
