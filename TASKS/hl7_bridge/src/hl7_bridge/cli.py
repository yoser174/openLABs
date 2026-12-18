"""Unified command-line interface for ``hl7-bridge``."""

from __future__ import annotations

import argparse
import sys
from datetime import date
from pathlib import Path
from typing import Sequence

import psycopg
from sqlalchemy import create_engine, text

from hl7_bridge import __version__
from hl7_bridge.config import (
    Settings,
    bundle_dir,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from hl7_bridge.db.engines import create_openlab_engine, create_simrs_engine
from hl7_bridge.db.openlab_repo import OpenLabRepo
from hl7_bridge.db.simrs_repo import SimrsRepo
from hl7_bridge.domain.hl7_builder import build_oml_o21, build_orm_o01
from hl7_bridge.domain.models import ValidatorDoctor
from hl7_bridge.domain.validator_router import ValidatorRouter
from hl7_bridge.logging_setup import configure_logging
from hl7_bridge.transport.mllp_client import MLLPClient
from hl7_bridge.transport.outbox import OutboxWriter
from hl7_bridge.workers.runner import DaemonRunner


def _default_migration_path() -> Path:
    candidates: list[Path] = [
        Path.cwd() / "migrations" / "0012_hl7_bridge.sql",
        Path.cwd() / "db" / "migrations" / "0012_hl7_bridge.sql",
        Path.cwd().parent.parent / "db" / "migrations" / "0012_hl7_bridge.sql",
    ]
    if is_frozen():
        exe_dir = Path(sys.executable).resolve().parent
        candidates.extend(
            [
                exe_dir / "migrations" / "0012_hl7_bridge.sql",
                exe_dir / "0012_hl7_bridge.sql",
            ]
        )
        meipass = bundle_dir()
        if meipass is not None:
            candidates.append(meipass / "migrations" / "0012_hl7_bridge.sql")

    file_parents = Path(__file__).resolve().parents
    if len(file_parents) > 4:
        candidates.append(file_parents[4] / "db" / "migrations" / "0012_hl7_bridge.sql")

    for path in candidates:
        if path.is_file():
            return path
    return candidates[-1]


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="hl7-bridge",
        description="High-performance modular HL7 Order & Cancellation bridge for OpenLab.",
    )
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    parser.add_argument(
        "--env-file",
        type=Path,
        default=None,
        help="Path to .env config file (auto-detected from CWD or executable folder if omitted).",
    )

    subparsers = parser.add_subparsers(dest="command", required=True)

    # check
    p_check = subparsers.add_parser(
        "check",
        help="Verify portable runtime, database drivers, migration SQL, and optional DB connectivity.",
    )
    p_check.add_argument(
        "--connect",
        action="store_true",
        help="Also test SQL connectivity (SELECT 1) to OpenLab PostgreSQL and SIMRS.",
    )

    # init-db
    p_init = subparsers.add_parser(
        "init-db",
        help="Apply PostgreSQL migration 0012_hl7_bridge.sql and verify connectivity.",
    )
    p_init.add_argument(
        "--migration-file",
        type=Path,
        default=None,
        help="Path to 0012_hl7_bridge.sql (auto-detected if omitted).",
    )

    # run
    p_run = subparsers.add_parser(
        "run",
        help="Run the long-running bridge worker daemon (or a single cycle with --once).",
    )
    p_run.add_argument(
        "--mode",
        choices=["all", "orders", "cancels"],
        default="all",
        help="Which worker loop(s) to run (default: all).",
    )
    p_run.add_argument(
        "--once",
        action="store_true",
        help="Execute one polling cycle and exit.",
    )
    p_run.add_argument(
        "--infinity",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="Enable or disable Cobas Infinity MLLP sending (overrides HL7_INFINITY_ENABLED).",
    )

    # send-one
    p_send = subparsers.add_parser(
        "send-one",
        help="Inspect, dry-run, or manually send a single registration number.",
    )
    p_send.add_argument(
        "no_pendaftaran",
        help="Nomor pendaftaran (visite_number_reference) from SIMRS.",
    )
    p_send.add_argument(
        "--cancel",
        action="store_true",
        help="Treat as cancellation (ORC|XO using sts_delete='1').",
    )
    p_send.add_argument(
        "--dry-run",
        action="store_true",
        help="Render the HL7 OML^O21 message without sending to Infinity or writing OpenLab DB.",
    )
    p_send.add_argument(
        "--infinity",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="Enable or disable Cobas Infinity MLLP sending (overrides HL7_INFINITY_ENABLED).",
    )

    # status
    subparsers.add_parser(
        "status",
        help="Show bridge watermarks, today's validator counts, and retry queue summary.",
    )

    # retries
    p_retries = subparsers.add_parser(
        "retries",
        help="Inspect or requeue failed orders in lis.hl7_retry_queue.",
    )
    p_retries.add_argument(
        "--requeue-dead",
        action="store_true",
        help="Reset all DEAD rows back to PENDING with attempts=0.",
    )
    p_retries.add_argument(
        "--limit",
        type=int,
        default=50,
        help="Maximum retry rows to display (default: 50).",
    )

    return parser


def _cmd_init_db(settings: Settings, migration_file: Path | None) -> int:
    sql_path = migration_file or _default_migration_path()
    if not sql_path.is_file():
        print(f"ERROR: Migration file not found: {sql_path}")
        return 1

    engine = create_openlab_engine(settings)
    repo = OpenLabRepo(engine, schema=settings.openlab_schema)
    try:
        repo.init_schema(sql_path)
    finally:
        engine.dispose()

    print(f"OK: Applied {sql_path} to OpenLab PostgreSQL ({settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db}).")
    return 0


def _cmd_run(settings: Settings, wire_logger, mode: str, once: bool) -> int:
    runner = DaemonRunner(settings, wire_logger=wire_logger)
    runner.run(mode=mode, once=once)  # type: ignore[arg-type]
    return 0


def _cmd_send_one(
    settings: Settings,
    wire_logger,
    no_pendaftaran: str,
    *,
    cancel: bool,
    dry_run: bool,
) -> int:
    simrs_engine = create_simrs_engine(settings)
    openlab_engine = create_openlab_engine(settings)
    simrs_repo = SimrsRepo(
        simrs_engine,
        schema=settings.simrs_schema,
        cancel_table=settings.simrs_cancel_table,
    )
    openlab_repo = OpenLabRepo(openlab_engine, schema=settings.openlab_schema)
    validator_router = ValidatorRouter(
        openlab_repo,
        ttl_sec=settings.validator_cache_ttl_sec,
    )

    try:
        orders = simrs_repo.fetch_orders_by_reg_nos([no_pendaftaran], cancelled=cancel)
        if not orders:
            kind = "cancelled items" if cancel else "active items"
            print(f"NOT FOUND: Order {no_pendaftaran!r} has no header or {kind} in SIMRS.")
            return 1

        order = orders[0]
        today = date.today()
        control_code = "XO" if cancel else "NW"

        if settings.file_outbox_enabled:
            existing = openlab_repo.fetch_nomor_lab([order.no_pendaftaran])
            order.nomor_lab = existing.get(order.no_pendaftaran, "")
            if not order.nomor_lab and not cancel and not dry_run:
                order.nomor_lab = openlab_repo.reserve_nomor_lab(1)[0]

        validator = ValidatorDoctor.EMPTY
        should_inc = False
        if settings.mllp_active:
            validator, should_inc = validator_router.select_validator(
                order.kd_poli,
                today=today,
                mutate=not dry_run and not cancel,
            )

        orm_msg: str | None = None
        if settings.file_outbox_enabled:
            _, orm_msg = build_orm_o01(
                order,
                control_code=control_code,
                sending_app=settings.orm_sending_app,
                sending_facility=settings.orm_sending_facility,
                receiving_app=settings.orm_receiving_app,
                receiving_facility=settings.orm_receiving_facility,
                pv1_patient_class=settings.orm_pv1_patient_class,
                pv1_admit_source=settings.orm_pv1_admit_source,
            )

        if settings.mllp_active or not settings.file_outbox_enabled:
            cid, hl7_msg = build_oml_o21(
                order,
                validator,
                control_code=control_code,
                include_cara_bayar_in_orc=(False if cancel else settings.include_cara_bayar_in_orc),
            )
            label = (
                f"OML^O21 ({control_code}) | no_reg={order.no_pendaftaran} | poli={order.kd_poli}"
                f" | validator={validator.dokter_id} | items={len(order.items)}"
            )
        else:
            cid, hl7_msg = order.order_number or order.no_pendaftaran, orm_msg or ""
            label = (
                f"ORM^O01 ({control_code}) | no_reg={order.no_pendaftaran} | items={len(order.items)}"
            )

        print(f"--- HL7 {label} ---")
        print(hl7_msg.replace("\r", "\n"), end="")
        print("--- END HL7 ---")

        if dry_run:
            print("DRY RUN: No message sent/written and no OpenLab DB changes written.")
            return 0

        if settings.file_outbox_enabled:
            outbox = OutboxWriter(
                settings.resolved_outbox_dir(),
                encoding=settings.outbox_encoding,
                filename_template=settings.outbox_filename_template,
            )
            result = outbox.write(
                orm_msg or "",
                order_key=order.order_number or order.no_pendaftaran,
                control_code=control_code,
            )
            print(f"OK: ORM^O01 file written to {result.path}")

        if settings.mllp_active:
            port = settings.infinity_cancel_port if cancel else settings.infinity_order_port
            with MLLPClient(
                settings.infinity_host,
                port,
                timeout_sec=settings.mllp_timeout_seconds,
                require_ack=settings.mllp_require_ack,
                encoding=settings.mllp_encoding,
                wire_logger=wire_logger,
            ) as mllp:
                ack = mllp.send_message(hl7_msg, expected_control_id=cid)

            print(f"ACK: code={ack.ack_code} control_id={ack.control_id} message={ack.text_message!r}")
            if not ack.is_accepted:
                return 2
        elif not settings.file_outbox_enabled:
            print("INFINITY DISABLED: Skipped MLLP send; proceeding to OpenLab DB update.")

        if cancel:
            openlab_repo.persist_cancel_order_atomic(
                order.no_pendaftaran,
                [item.kode_tindakan for item in order.items],
            )
            print(f"OK: Removed {len(order.items)} cancelled item(s) from lis.worklist_tindakan.")
        else:
            openlab_repo.persist_new_order_atomic(
                order,
                increment_validator_id=validator.dokter_id if should_inc else None,
                validator_date=today,
            )
            print(f"OK: Saved header and {len(order.items)} item(s) to OpenLab worklist.")
        return 0
    finally:
        simrs_engine.dispose()
        openlab_engine.dispose()


def _cmd_status(settings: Settings) -> int:
    engine = create_openlab_engine(settings)
    repo = OpenLabRepo(engine, schema=settings.openlab_schema)
    try:
        states = repo.list_states()
        counts = repo.get_validator_counts(date.today())
        retries = repo.list_retries(limit=200)
        resends = repo.fetch_resend_queue(limit=200)
    finally:
        engine.dispose()

    print("=== Stream Watermarks (lis.hl7_bridge_state) ===")
    if not states:
        print("  (empty)")
    for st in states:
        print(f"  - {st.stream_name}: watermark_ts={st.watermark_ts} tie={st.watermark_tiebreaker!r} updated_at={st.updated_at}")

    print("\n=== Today Validator Counts (lis.hl7_validator_counter) ===")
    if not counts:
        print("  (none)")
    for doc_id, count in sorted(counts.items()):
        print(f"  - {doc_id}: {count}")

    pending = sum(1 for r in retries if r.status == "PENDING")
    dead = sum(1 for r in retries if r.status == "DEAD")
    print(f"\n=== Queues ===")
    print(f"  - kirim_order pending: {len(resends)}")
    print(f"  - retry_queue pending: {pending}, dead: {dead}")

    print("\n=== Infinity MLLP ===")
    if settings.mllp_active:
        print(
            f"  - status: ENABLED ({settings.infinity_host}, "
            f"order={settings.infinity_order_port}, cancel={settings.infinity_cancel_port}, "
            f"require_ack={settings.mllp_require_ack})"
        )
    else:
        print(
            f"  - status: DISABLED (MLLP not active; "
            f"target={settings.infinity_host}:{settings.infinity_order_port}/{settings.infinity_cancel_port})"
        )

    print("\n=== Transport & Outbox ===")
    print(f"  - transport: {settings.transport}")
    if settings.file_outbox_enabled:
        print(f"  - outbox dir: {settings.resolved_outbox_dir()}")
    return 0


def _cmd_retries(settings: Settings, *, requeue_dead: bool, limit: int) -> int:
    engine = create_openlab_engine(settings)
    repo = OpenLabRepo(engine, schema=settings.openlab_schema)
    try:
        if requeue_dead:
            count = repo.requeue_dead_retries()
            print(f"OK: Requeued {count} DEAD row(s) to PENDING.")
        rows = repo.list_retries(limit=limit)
    finally:
        engine.dispose()

    if not rows:
        print("Retry queue is empty.")
        return 0

    for row in rows:
        print(
            f"[{row.id}] {row.status:<7} action={row.action_type} no_reg={row.no_pendaftaran} "
            f"attempts={row.attempts} next={row.next_retry_at} err={row.last_error!r}"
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

    print("=== hl7-bridge Runtime Check ===")
    print(f"python         : {py_ver} (frozen={frozen_flag})")
    print(f"env_file       : {env_file} ({'exists' if env_file.is_file() else 'missing'})")
    print(f"log_dir        : {log_dir}")
    print(f"migration_sql  : {sql_path} ({'exists' if sql_exists else 'missing'})")
    print(
        f"simrs_target   : {settings.simrs_host}:{settings.simrs_port}/{settings.simrs_db} "
        f"(schema={settings.simrs_schema}, cancel_table={settings.simrs_cancel_table})"
    )
    print(
        f"openlab_target : {settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db} "
        f"(schema={settings.openlab_schema})"
    )
    inf_state = "ENABLED" if settings.infinity_enabled else "DISABLED"
    print(
        f"infinity_target: {settings.infinity_host} "
        f"(order={settings.infinity_order_port}, cancel={settings.infinity_cancel_port}, "
        f"enabled={inf_state}, require_ack={settings.mllp_require_ack})"
    )
    print(
        f"transport      : {settings.transport} "
        f"(mllp_active={settings.mllp_active}, file_outbox={settings.file_outbox_enabled})"
    )
    if settings.file_outbox_enabled:
        print(f"outbox_dir     : {settings.resolved_outbox_dir(base_dir)}")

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

        simrs_engine = create_simrs_engine(settings)
        try:
            with simrs_engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            print("connect.simrs  : OK")
        except Exception as exc:
            ok = False
            print(f"connect.simrs  : FAIL ({exc})")
        finally:
            simrs_engine.dispose()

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
    if getattr(args, "infinity", None) is not None:
        settings = settings.model_copy(update={"infinity_enabled": args.infinity})
    log_base_dir = env_file.resolve().parent if env_file.is_file() else runtime_base_dir()

    if args.command == "check":
        return _cmd_check(
            settings,
            env_file,
            test_connect=args.connect,
            base_dir=log_base_dir,
        )
    if args.command == "run":
        wire_logger = configure_logging(settings, base_dir=log_base_dir)
        return _cmd_run(settings, wire_logger, args.mode, args.once)
    if args.command == "init-db":
        return _cmd_init_db(settings, args.migration_file)
    if args.command == "send-one":
        wire_logger = configure_logging(settings, base_dir=log_base_dir)
        return _cmd_send_one(
            settings,
            wire_logger,
            args.no_pendaftaran,
            cancel=args.cancel,
            dry_run=args.dry_run,
        )
    if args.command == "status":
        return _cmd_status(settings)
    if args.command == "retries":
        return _cmd_retries(settings, requeue_dead=args.requeue_dead, limit=args.limit)

    parser.print_help()
    return 1
