"""Unified CLI for ``simrs-master-sync``."""

from __future__ import annotations

import argparse
import logging
import sys
from datetime import datetime, timedelta
from pathlib import Path
from typing import Sequence

from psycopg.errors import InsufficientPrivilege
from sqlalchemy import text

from simrs_master_sync import __version__
from simrs_master_sync.config import (
    Settings,
    bundle_dir,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from simrs_master_sync.db.engines import create_openlab_engine, create_simrs_engine
from simrs_master_sync.db.openlab_writer import MasterWriter
from simrs_master_sync.db.simrs_reader import (
    fetch_unit_context,
    fetch_unit_monthly,
    fetch_unit_rows,
    fetch_unit_top_doctors,
    fetch_unit_top_guarantors,
    fetch_unit_top_items,
    fetch_ward_rows,
    fetch_ward_unit_pairs,
)
from simrs_master_sync.domain.summarize import summarize_units, summarize_wards

log = logging.getLogger("simrs_master_sync")


_MIGRATION_FILES = (
    "0036_simrs_master.sql",
    "0037_ward_unit_hierarchy.sql",
)


def _migration_roots() -> list[Path]:
    """Directories that may hold the migration SQL files (source + portable)."""
    roots: list[Path] = [
        Path.cwd() / "migrations",
        Path.cwd() / "db" / "migrations",
        Path.cwd().parent.parent / "db" / "migrations",
    ]
    if is_frozen():
        exe_dir = Path(sys.executable).resolve().parent
        roots.extend([exe_dir / "migrations", exe_dir])
        unpacked = bundle_dir()
        if unpacked is not None:
            roots.append(unpacked / "migrations")

    file_parents = Path(__file__).resolve().parents
    if len(file_parents) > 4:
        roots.append(file_parents[4] / "db" / "migrations")
    return roots


def _default_migration_paths() -> list[Path]:
    """Locate 0036 then 0037 across source tree and portable layouts."""
    roots = _migration_roots()
    paths: list[Path] = []
    for name in _MIGRATION_FILES:
        found = next((root / name for root in roots if (root / name).is_file()), None)
        paths.append(found or roots[-1] / name)
    return paths


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="simrs-master-sync",
        description="Rekap read-only master ruangan & unit lab SIMRS -> lis.mst_* OpenLab.",
    )
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    parser.add_argument(
        "--env-file",
        type=Path,
        default=None,
        help="Path to .env (auto-detected from CWD or executable folder if omitted).",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    p_check = subparsers.add_parser("check", help="Verify config, tables, and SIMRS read-only session.")
    p_check.add_argument("--connect", action="store_true", help="Also test DB connectivity.")

    p_init = subparsers.add_parser(
        "init-db",
        help="Apply 0036_simrs_master.sql + 0037_ward_unit_hierarchy.sql to OpenLab.",
    )
    p_init.add_argument(
        "--migration-file",
        type=Path,
        default=None,
        help="Apply only this SQL file (default: 0036 then 0037).",
    )

    p_sync = subparsers.add_parser("sync", help="Recap SIMRS and upsert into the OpenLab master tables.")
    p_sync.add_argument("--full", action="store_true", help="Ignore MST_RECAP_DAYS and read all history.")
    p_sync.add_argument("--dry-run", action="store_true", help="Fetch and summarize without writing.")

    subparsers.add_parser("status", help="Show master row counts, last sync, and unmapped units.")

    p_inspect = subparsers.add_parser(
        "inspect-unit",
        aliases=["analyze-unit"],
        help="Analisa satu kode unit lab (read-only SIMRS, tanpa menulis apa pun).",
    )
    p_inspect.add_argument("kd_unit", help="Kode service_unit_id yang ingin dianalisa.")
    p_inspect.add_argument(
        "--days",
        type=int,
        default=None,
        help="Jendela hari ke belakang; 0 = semua riwayat; default MST_RECAP_DAYS.",
    )
    p_inspect.add_argument("--limit", type=int, default=25, help="Maksimum baris distribusi.")
    return parser


def _cmd_init_db(settings: Settings, migration_file: Path | None) -> int:
    if migration_file is not None:
        if not migration_file.is_file():
            print(f"ERROR: Migration file not found: {migration_file}")
            return 1
        paths = [migration_file]
    else:
        paths = _default_migration_paths()
        missing = [path for path in paths if not path.is_file()]
        if missing:
            print("ERROR: Migration file not found: " + ", ".join(str(p) for p in missing))
            return 1

    engine = create_openlab_engine(settings)
    applied: list[Path] = []
    try:
        if migration_file is None and MasterWriter(
            engine, schema=settings.openlab_schema
        ).migration_applied():
            print("OK: 0036 + 0037 sudah terpasang (hierarki ruangan -> unit + seed).")
            return 0

        raw_conn = engine.raw_connection()
        try:
            raw_conn.autocommit = True
            with raw_conn.cursor() as cur:
                for path in paths:
                    sql_script = path.read_text(encoding="utf-8")
                    try:
                        cur.execute(sql_script, prepare=False)
                    except TypeError:
                        cur.execute(sql_script)
                    applied.append(path)
        finally:
            raw_conn.close()
    except InsufficientPrivilege:
        print(
            "ERROR: user OpenLab tidak punya hak CREATE pada schema "
            f"'{settings.openlab_schema}'. Jalankan migration sebagai owner "
            "(mis. lis_owner) atau minta DBA menerapkan 0036_simrs_master.sql "
            "lalu 0037_ward_unit_hierarchy.sql."
        )
        return 1
    finally:
        engine.dispose()

    print(
        f"OK: Applied {len(applied)} migration(s) to OpenLab "
        f"({settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db}): "
        + ", ".join(path.name for path in applied)
    )
    return 0


def _cmd_check(settings: Settings, env_file: Path, *, connect: bool) -> int:
    ok = True
    print("=== simrs-master-sync Runtime Check ===")
    print(f"python         : {sys.version.split()[0]} (frozen={is_frozen()})")
    print(f"env_file       : {env_file} ({'exists' if env_file.is_file() else 'missing'})")
    print(
        f"simrs_target   : {settings.simrs_host}:{settings.simrs_port}/{settings.simrs_db}"
        f" (schema={settings.simrs_schema}, READ-ONLY)"
    )
    print(
        f"openlab_target : {settings.openlab_host}:{settings.openlab_port}/{settings.openlab_db}"
        f" (schema={settings.openlab_schema})"
    )
    window = "semua riwayat" if settings.recap_days == 0 else f"{settings.recap_days} hari"
    print(f"recap_window   : {window} (timeout={settings.statement_timeout_sec}s)")

    openlab_engine = create_openlab_engine(settings)
    simrs_engine = create_simrs_engine(settings)
    try:
        writer = MasterWriter(openlab_engine, schema=settings.openlab_schema)
        try:
            ward_ready, unit_ready = writer.tables_ready()
        except Exception as exc:
            ward_ready = unit_ready = False
            ok = False
            print(f"tables         : FAIL ({exc})")
        else:
            print(
                f"tables         : mst_ruangan={'OK' if ward_ready else 'MISSING'}, "
                f"mst_unit_lab={'OK' if unit_ready else 'MISSING'}"
            )
            ok = ok and ward_ready and unit_ready

        if connect:
            try:
                with simrs_engine.connect() as conn:
                    readonly = conn.execute(
                        text("SELECT current_setting('default_transaction_read_only')")
                    ).scalar()
                    conn.execute(text("SELECT 1"))
                print(f"connect.simrs  : OK (read_only={readonly})")
                if str(readonly).lower() != "on":
                    ok = False
            except Exception as exc:
                ok = False
                print(f"connect.simrs  : FAIL ({exc})")

            try:
                with openlab_engine.connect() as conn:
                    conn.execute(text("SELECT 1"))
                print("connect.openlab: OK")
            except Exception as exc:
                ok = False
                print(f"connect.openlab: FAIL ({exc})")
    finally:
        simrs_engine.dispose()
        openlab_engine.dispose()

    return 0 if ok else 1


def _cmd_sync(settings: Settings, *, full: bool, dry_run: bool) -> int:
    since = None if full else settings.recap_since()
    window = "semua riwayat" if since is None else f"sejak {since:%Y-%m-%d %H:%M}"

    simrs_engine = create_simrs_engine(settings)
    openlab_engine = create_openlab_engine(settings)
    try:
        wards = summarize_wards(
            fetch_ward_rows(simrs_engine, schema=settings.simrs_schema, since=since),
            fetch_ward_unit_pairs(simrs_engine, schema=settings.simrs_schema, since=since),
        )
        units = summarize_units(
            fetch_unit_rows(simrs_engine, schema=settings.simrs_schema, since=since)
        )
        unknown = [u for u in units if u.nm_unit is None]

        print(f"Rekap SIMRS ({window}): {len(wards)} ruangan, {len(units)} unit lab.")
        for unit in unknown:
            print(f"  NEEDS REVIEW: kd_unit={unit.kode!r} jml_order={unit.jml_order} (nm_unit belum dipetakan)")
        log.info(
            "SIMRS recap fetched",
            extra={"wards": len(wards), "units": len(units), "unknown_units": len(unknown)},
        )

        if dry_run:
            for ward in wards[:10]:
                parent = (
                    f" -> unit {ward.parent_kd_unit}"
                    if ward.parent_kd_unit
                    else " (tanpa induk)"
                )
                print(f"  ruangan {ward.kode} ^ {ward.nama}{parent} (jml={ward.jml_order})")
            for unit in units[:10]:
                print(f"  unit    {unit.kode} ^ {unit.nm_unit or '-'} (jml={unit.jml_order})")
            print("DRY RUN: no rows written.")
            return 0

        writer = MasterWriter(openlab_engine, schema=settings.openlab_schema)
        ward_ready, unit_ready = writer.tables_ready()
        if not (ward_ready and unit_ready):
            print("ERROR: Tabel master belum ada. Jalankan 'init-db' lebih dulu.")
            return 1

        # Unit dulu: mst_ruangan.parent_kd_unit ber-FK ke mst_unit_lab.
        u_ins, u_upd = writer.upsert_units(units)
        w_ins, w_upd = writer.upsert_wards(wards)
        print(
            f"OK: mst_unit_lab +{u_ins}/~{u_upd}, mst_ruangan +{w_ins}/~{w_upd} "
            f"(inserted/updated pada {datetime.now():%Y-%m-%d %H:%M:%S})."
        )
        if unknown:
            print(
                f"CATATAN: {len(unknown)} kode unit belum punya nama; "
                "isi nm_unit manual di lis.mst_unit_lab."
            )
        return 0
    finally:
        simrs_engine.dispose()
        openlab_engine.dispose()


def _cmd_inspect_unit(
    settings: Settings,
    kd_unit: str,
    *,
    days: int | None,
    limit: int,
) -> int:
    kd_unit = kd_unit.strip()
    if not kd_unit:
        print("ERROR: kode unit kosong.")
        return 1

    if days is None:
        since = settings.recap_since()
    elif days <= 0:
        since = None
    else:
        since = datetime.now() - timedelta(days=days)
    window = "semua riwayat" if since is None else f"sejak {since:%Y-%m-%d %H:%M}"

    simrs_engine = create_simrs_engine(settings)
    try:
        ctx = fetch_unit_context(
            simrs_engine,
            kd_unit,
            schema=settings.simrs_schema,
            since=since,
            limit=limit,
        )
        top_items = fetch_unit_top_items(
            simrs_engine, kd_unit, schema=settings.simrs_schema, since=since
        )
        top_doctors = fetch_unit_top_doctors(
            simrs_engine, kd_unit, schema=settings.simrs_schema, since=since
        )
        guarantors = fetch_unit_top_guarantors(
            simrs_engine, kd_unit, schema=settings.simrs_schema, since=since
        )
        monthly = fetch_unit_monthly(
            simrs_engine, kd_unit, schema=settings.simrs_schema, since=since
        )
    finally:
        simrs_engine.dispose()

    print(f"=== Analisa Unit {kd_unit} (SIMRS read-only) ===")
    print(f"window      : {window}")
    print(f"total order : {ctx.total_orders}")

    openlab_engine = create_openlab_engine(settings)
    master_error: str | None = None
    try:
        writer = MasterWriter(openlab_engine, schema=settings.openlab_schema)
        unit_ready = writer.tables_ready()[1]
        master = writer.get_unit(kd_unit) if unit_ready else None
    except Exception as exc:  # OpenLab opsional; analisa SIMRS tetap berguna
        unit_ready = False
        master = None
        master_error = str(exc)
    finally:
        openlab_engine.dispose()

    if master_error is not None:
        print(f"master      : tidak bisa dibaca ({master_error})")
    elif not unit_ready:
        print("master      : tabel lis.mst_unit_lab belum ada")
    elif master is None:
        print("master      : belum ada baris untuk kode ini")
    else:
        print(
            "master      : nm_unit={nm}, jml_order={jml}".format(
                nm=master["nm_unit"] or "(NULL - perlu review)",
                jml=master["jml_order"],
            )
        )

    if not ctx.rows:
        print("distribusi  : tidak ada order pada window ini.")
        return 0

    print("distribusi  : reg_unit | ward | jml | periode")
    for row in ctx.rows:
        first = f"{row.first_seen:%Y-%m-%d}" if row.first_seen else "-"
        last = f"{row.last_seen:%Y-%m-%d}" if row.last_seen else "-"
        ward = f"{row.ward_id} {row.ward_name}".strip()
        print(
            f"  {row.reg_unit or '-'} | {ward or '-'} | {row.jml_order} | {first} .. {last}"
        )

    def _print_counts(title: str, rows: list) -> None:
        if not rows:
            return
        print(f"{title}:")
        for item in rows:
            print(f"  {item.label} | {item.jml_order}")

    _print_counts("tindakan teratas", top_items)
    _print_counts("dokter teratas  ", top_doctors)
    _print_counts("penjamin        ", guarantors)
    _print_counts("tren bulanan    ", monthly)

    if master is not None and master["nm_unit"] is None:
        print("CATATAN: isi nm_unit manual di lis.mst_unit_lab.")
    return 0


def _cmd_status(settings: Settings) -> int:
    engine = create_openlab_engine(settings)
    try:
        writer = MasterWriter(engine, schema=settings.openlab_schema)
        ward_ready, unit_ready = writer.tables_ready()
        if not (ward_ready and unit_ready):
            print("Master tables belum ada. Jalankan 'init-db' lebih dulu.")
            return 1
        info = writer.status()
    finally:
        engine.dispose()

    print("=== OpenLab SIMRS Master ===")
    print(f"  mst_ruangan  : {info['ruangan']} baris")
    print(f"  mst_unit_lab : {info['unit']} baris")
    print(f"  last_synced  : {info['last_synced']}")
    hierarchy = info["hierarchy"]  # type: ignore[assignment]
    if hierarchy:
        print(f"  hierarki     : {len(hierarchy)} unit lab dengan ruangan anak")
        for kd, nm, child_count in hierarchy:
            print(f"    - {kd} ^ {nm or '-'} -> {child_count} ruangan")
    orphans = int(info["orphan_wards"])  # type: ignore[arg-type]
    if orphans:
        print(f"  tanpa induk  : {orphans} ruangan (parent_kd_unit NULL)")
    unknown = info["unknown_units"]  # type: ignore[assignment]
    if unknown:
        print(f"  perlu review : {len(unknown)} kode unit tanpa nama")
        for kode, jml in unknown:
            print(f"    - {kode}: jml_order={jml}")
    return 0


def _configure_logging(settings: Settings, base_dir: Path) -> None:
    log_dir = settings.resolved_log_dir(base_dir)
    log_dir.mkdir(parents=True, exist_ok=True)
    level = getattr(logging, settings.log_level.upper(), logging.INFO)
    handlers: list[logging.Handler] = [
        logging.FileHandler(log_dir / "simrs_master_sync.log", encoding="utf-8"),
        logging.StreamHandler(),
    ]
    logging.basicConfig(
        level=level,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
        handlers=handlers,
        force=True,
    )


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
    _configure_logging(settings, log_base_dir)

    if args.command == "check":
        return _cmd_check(settings, env_file, connect=args.connect)
    if args.command == "init-db":
        return _cmd_init_db(settings, args.migration_file)
    if args.command == "sync":
        return _cmd_sync(settings, full=args.full, dry_run=args.dry_run)
    if args.command in ("inspect-unit", "analyze-unit"):
        return _cmd_inspect_unit(
            settings,
            args.kd_unit,
            days=args.days,
            limit=args.limit,
        )
    if args.command == "status":
        return _cmd_status(settings)

    parser.print_help()
    return 1
