"""Command-line interface for ``infinity-test-recap``."""

from __future__ import annotations

import argparse
import json
import logging
import sys
import traceback
from collections import Counter
from datetime import date, timedelta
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
from infinity_test_recap.db.schema_inspector import (
    ALL_DOMAINS,
    DEFAULT_INSPECT_DOMAINS,
    KNOWN_QC_TABLES,
    InfinitySchemaInspector,
    render_markdown,
    report_to_dict,
)
from infinity_test_recap.db.unregistered_inspector import (
    InfinityUnregisteredInspector,
    render_unregistered_markdown,
)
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

    p_schema = subparsers.add_parser(
        "inspect-schema",
        help="Discover and analyze Cobas Infinity tables, columns, indexes, and CPRR readiness (read-only).",
    )
    p_schema.add_argument(
        "--schema",
        default="SQLUser",
        help="Cobas Infinity schema to inspect (default: SQLUser).",
    )
    p_schema.add_argument(
        "--tables",
        default=None,
        help="Comma-separated table names to inspect explicitly instead of auto-discovery.",
    )
    p_schema.add_argument(
        "--domains",
        default=",".join(DEFAULT_INSPECT_DOMAINS),
        help=(
            "Comma-separated domains to inspect when --tables is omitted "
            f"(default: {','.join(DEFAULT_INSPECT_DOMAINS)})."
        ),
    )
    p_schema.add_argument(
        "--samples",
        type=int,
        default=0,
        help="Fetch up to N sanitized preview rows on non-PII tables (default: 0).",
    )
    p_schema.add_argument(
        "--no-probe",
        action="store_true",
        help="Skip TOP 1 data-existence probe (metadata only).",
    )
    p_schema.add_argument(
        "--list-all",
        action="store_true",
        help="Include unmatched 'other' tables in the Markdown report.",
    )
    p_schema.add_argument(
        "--max-tables",
        type=int,
        default=60,
        help="Maximum number of prioritized tables to deep-inspect (default: 60).",
    )
    p_schema.add_argument(
        "--out-dir",
        type=Path,
        default=None,
        help="Output directory for infinity_schema_report.{md,json} (defaults to log_dir).",
    )

    p_unreg = subparsers.add_parser(
        "inspect-unregistered",
        help="Diagnose analyzer runs executed without a registered SIMRS order/Sample ID (read-only).",
    )
    p_unreg.add_argument(
        "--schema",
        default="SQLUser",
        help="Cobas Infinity schema to inspect (default: SQLUser).",
    )
    p_unreg.add_argument(
        "--period",
        default=None,
        help="Optional YYYYMM period window (overrides --days when provided).",
    )
    p_unreg.add_argument(
        "--days",
        type=int,
        default=30,
        help="Number of trailing days to inspect when --period is omitted (default: 30).",
    )
    p_unreg.add_argument(
        "--samples",
        type=int,
        default=30,
        help="Maximum sanitized operational sample rows per pathway (default: 30).",
    )
    p_unreg.add_argument(
        "--trace-per-instrument",
        type=int,
        default=15,
        help="Maximum bounded tconTraces rows sampled per instrument (default: 15).",
    )
    p_unreg.add_argument(
        "--out-dir",
        type=Path,
        default=None,
        help="Output directory for infinity_unregistered_report.{md,json} (defaults to log_dir).",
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
            print(
                f"    qc_cal      : qc_runs={stats.qc_runs_total} cal_runs={stats.cal_runs_total} "
                f"(rows={stats.qc_cal_fetched}) | bottles_rows={stats.bottles_fetched}"
            )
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


def _parse_csv_arg(value: str | None) -> list[str] | None:
    if not value:
        return None
    items = [part.strip() for part in value.split(",") if part.strip()]
    return items or None


def _cmd_inspect_schema(settings: Settings, args: argparse.Namespace, base_dir: Path) -> int:
    tables_arg = _parse_csv_arg(args.tables)
    domains_arg = _parse_csv_arg(args.domains)
    if domains_arg is not None:
        unknown_domains = [d for d in domains_arg if d.lower() not in ALL_DOMAINS]
        if unknown_domains:
            print(
                f"WARNING: Domain tidak dikenal diabaikan ({', '.join(unknown_domains)}); "
                f"pilihan valid: {', '.join(ALL_DOMAINS)}"
            )

    inf_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    inspector = InfinitySchemaInspector(inf_client, settings)
    try:
        report = inspector.analyze(
            schema=args.schema,
            tables=tables_arg,
            domains=domains_arg,
            samples=max(int(args.samples), 0),
            probe_data=not bool(args.no_probe),
            max_tables=max(int(args.max_tables), 1),
        )
    finally:
        inf_client.close()

    out_dir = Path(args.out_dir) if args.out_dir is not None else settings.resolved_log_dir(base_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    md_path = out_dir / "infinity_schema_report.md"
    json_path = out_dir / "infinity_schema_report.json"

    md_path.write_text(
        render_markdown(report, include_other_tables=bool(args.list_all)),
        encoding="utf-8",
    )
    json_path.write_text(
        json.dumps(report_to_dict(report), indent=2, ensure_ascii=False),
        encoding="utf-8",
    )

    print("=== Infinity Schema Analysis (READ-ONLY) ===")
    print(f"Infinity target: {report.target_summary}")
    print(
        f"Schema         : {report.schema} "
        f"(total_tables={report.total_tables_in_schema}, inspected={len(report.inspected_tables)})"
    )
    domain_summary = ", ".join(
        f"{dom}={len(report.tables_by_domain.get(dom, []))}" for dom in ALL_DOMAINS
    )
    print(f"Domains        : {domain_summary}")

    inspected_by_lower = {t.table_name.lower(): t for t in report.inspected_tables}
    print("Known QC tables:")
    for qc_name in KNOWN_QC_TABLES:
        tbl = inspected_by_lower.get(qc_name.lower())
        if tbl is None:
            print(f"  - {qc_name}: (not inspected)")
        else:
            status = (
                "HAS DATA"
                if tbl.has_data is True
                else ("EMPTY" if tbl.has_data is False else (f"ERR: {tbl.probe_error}" if tbl.probe_error else "NO PROBE"))
            )
            print(f"  - {tbl.table_name}: cols={len(tbl.columns)} idxs={len(tbl.indexes)} status={status}")

    extra_highlights = [
        t
        for t in report.inspected_tables
        if t.domain in {"calibration", "reagent", "rerun_dilution_alarm"}
    ]
    if extra_highlights:
        print("Calibration / Reagent / Rerun-Alarm discovered:")
        for t in extra_highlights[:20]:
            status = (
                "HAS DATA"
                if t.has_data is True
                else ("EMPTY" if t.has_data is False else ("ERR" if t.probe_error else "NO PROBE"))
            )
            print(f"  - {t.table_name} [{t.domain}]: cols={len(t.columns)} status={status}")
        if len(extra_highlights) > 20:
            print(f"  ... (+{len(extra_highlights) - 20} lainnya di laporan)")

    for warn in report.warnings:
        print(f"WARNING        : {warn}")

    print(f"Markdown report: {md_path.resolve()}")
    print(f"JSON report    : {json_path.resolve()}")
    return 0


def _cmd_inspect_unregistered(
    settings: Settings,
    args: argparse.Namespace,
    base_dir: Path,
) -> int:
    if args.period:
        start_date, end_date = parse_period(args.period)
    else:
        days = max(int(args.days), 1)
        end_date = date.today() + timedelta(days=1)
        start_date = end_date - timedelta(days=days)

    inf_client = InfinityReadOnlyClient(
        settings.resolved_infinity_connection_string(),
        connect_timeout_sec=settings.infinity_connect_timeout_sec,
        query_timeout_sec=settings.infinity_query_timeout_sec,
        param_mode=settings.infinity_param_mode,
    )
    inspector = InfinityUnregisteredInspector(inf_client, settings)
    try:
        report = inspector.inspect(
            schema=args.schema,
            start_date=start_date,
            end_date=end_date,
            samples=max(int(args.samples), 0),
            trace_per_instrument=max(int(args.trace_per_instrument), 0),
        )
    finally:
        inf_client.close()

    out_dir = Path(args.out_dir) if args.out_dir is not None else settings.resolved_log_dir(base_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    md_path = out_dir / "infinity_unregistered_report.md"
    json_path = out_dir / "infinity_unregistered_report.json"

    md_path.write_text(render_unregistered_markdown(report), encoding="utf-8")
    json_path.write_text(
        json.dumps(report.to_dict(), indent=2, ensure_ascii=False),
        encoding="utf-8",
    )

    total_runs = sum(r.total_runs for r in report.order_breakdown)
    no_ext_runs = sum(r.total_runs for r in report.order_breakdown if not r.has_ext_sample_id)
    no_demo_runs = sum(
        r.total_runs
        for r in report.order_breakdown
        if (not r.with_demographics or not r.has_patient)
    )

    print("=== Infinity Unregistered Runs Diagnostic (READ-ONLY) ===")
    print(f"Schema         : {report.schema}")
    print(
        f"Window         : {report.start_date} .. < {report.end_date} "
        f"($HOROLOG {report.horolog_start} .. < {report.horolog_end})"
    )
    print(
        f"Jalur A Runs   : total={total_runs}, no_ExtSampleID={no_ext_runs}, "
        f"no_Demographics/Patient={no_demo_runs}, samples={len(report.unregistered_samples)}"
    )
    print(
        f"Jalur B Traces : incidence_codes={len(report.incidence_summary)}, "
        f"incidence_samples={len(report.incidence_samples)}, "
        f"trace_patterns={len(report.trace_summary)}, "
        f"working_conditions={len(report.working_conditions_rows)}"
    )
    for warn in report.warnings:
        print(f"WARNING        : {warn}")
    print(f"Markdown report: {md_path.resolve()}")
    print(f"JSON report    : {json_path.resolve()}")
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
        if args.command == "inspect-schema":
            _configure_quiet_cli_logging()
            return _cmd_inspect_schema(settings, args, base_dir)
        if args.command == "inspect-unregistered":
            _configure_quiet_cli_logging()
            return _cmd_inspect_unregistered(settings, args, base_dir)
    except PeriodError as exc:
        print(f"ERROR: {exc}")
        return 2
    except Exception as exc:
        traceback.print_exc()
        print(f"ERROR: {exc}")
        return 1

    parser.print_help()
    return 1
