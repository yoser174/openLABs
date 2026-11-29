"""Command-line interface for ``openlab-backup``."""

from __future__ import annotations

import argparse
import json
import logging
import os
import shutil
import subprocess
import sys
import traceback
import zipfile
from datetime import datetime
from pathlib import Path
from typing import Sequence

import structlog

from openlab_backup import __version__
from openlab_backup.bundle import (
    create_bundle,
    read_manifest,
    verify_bundle,
    write_sha256_sidecar,
)
from openlab_backup.config import (
    Settings,
    is_frozen,
    resolve_env_file,
    runtime_base_dir,
)
from openlab_backup.jobs.base import JobResult
from openlab_backup.jobs.db_dump import build_dump_command, run_db_dump
from openlab_backup.jobs.jasper_export import (
    build_export_command,
    run_jasper_export,
    stage_keystore,
)
from openlab_backup.logging_setup import configure_logging
from openlab_backup.manifest import (
    MANIFEST_NAME,
    RESTORE_README_NAME,
    build_manifest,
    render_restore_readme,
    sha256_file,
    write_json,
)
from openlab_backup.retention import cleanup, list_bundles

logger = structlog.get_logger(__name__)


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="openlab-backup",
        description=(
            "Backup OpenLABs: PostgreSQL dump + JasperReports Server export "
            "dibungkus menjadi satu file zip."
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

    p_check = subparsers.add_parser("check", help="Verify tools, folders, and optional connectivity.")
    p_check.add_argument(
        "--connect",
        action="store_true",
        help="Also test pg_dump read access to the target database (schema-only probe).",
    )

    p_run = subparsers.add_parser("run", help="Create one backup bundle (database + Jasper).")
    p_run.add_argument("--db-only", action="store_true", help="Backup database only.")
    p_run.add_argument("--jasper-only", action="store_true", help="Export Jasper only.")
    p_run.add_argument("--dry-run", action="store_true", help="Show the plan without writing anything.")
    p_run.add_argument("--no-cleanup", action="store_true", help="Skip retention cleanup after backup.")

    subparsers.add_parser("list", help="List stored bundles with status and contents.")

    p_verify = subparsers.add_parser("verify", help="Verify zip integrity and checksums of a bundle.")
    p_verify.add_argument("bundle", type=Path, help="Path to openlab_backup_*.zip")

    p_cleanup = subparsers.add_parser("cleanup", help="Delete bundles older than the retention policy.")
    p_cleanup.add_argument("--days", type=int, default=None, help="Override BAK_RETENTION_DAYS for this run.")
    return parser


def _configure_quiet_cli_logging() -> None:
    structlog.configure(
        wrapper_class=structlog.make_filtering_bound_logger(logging.WARNING),
        cache_logger_on_first_use=False,
    )


def _human_mb(size: int) -> str:
    return f"{size / (1024 * 1024):.1f} MB"


def _warn_low_disk(settings: Settings, output_dir: Path) -> bool:
    try:
        free = shutil.disk_usage(output_dir).free
    except OSError:
        return False
    if free < settings.min_free_gb * 1024**3:
        print(
            f"WARNING: sisa disk {output_dir} hanya {free / 1024**3:.1f} GB "
            f"(minimum disarankan {settings.min_free_gb:.1f} GB)"
        )
        return True
    return False


def _print_dry_run(settings: Settings, *, do_db: bool, do_jasper: bool) -> None:
    print("=== openlab-backup dry run ===")
    if do_db:
        pg_dump = settings.resolved_pg_dump()
        if pg_dump is None:
            print("DB      : FAIL pg_dump tidak ditemukan")
        else:
            dest = Path("<OUTPUT>") / "openlab.dump"
            print("DB      : " + " ".join(build_dump_command(settings, pg_dump, dest)))
            print(f"          target={settings.db_target_summary()} timeout={settings.db_timeout_sec}s")
    else:
        print("DB      : skipped")

    if do_jasper:
        java = settings.resolved_java()
        if java is None:
            print("Jasper  : FAIL java tidak ditemukan")
        else:
            dest = Path("<OUTPUT>") / "jasperserver.zip"
            print("Jasper  : " + " ".join(build_export_command(java, dest)))
            print(f"          cwd={settings.buildomatic_dir} timeout={settings.jasper_timeout_sec}s")
    else:
        print("Jasper  : skipped")
    print(f"Output  : {Path(settings.output_dir).resolve()}")
    print(f"Retensi : {settings.retention_days} hari (keep_min={settings.keep_min})")


def _job_summary_line(result: JobResult) -> str:
    label = "Database" if result.name == "database" else "Jasper  "
    if result.status == "skipped":
        return f"{label}: skipped"
    if result.status == "failed":
        return f"{label}: FAIL ({result.error})"
    return (
        f"{label}: OK {_human_mb(result.bytes)} sha256={result.sha256[:12]}... "
        f"({result.duration_sec:.1f}s)"
    )


def _cmd_run(settings: Settings, args: argparse.Namespace) -> int:
    if args.db_only and args.jasper_only:
        print("ERROR: --db-only dan --jasper-only tidak bisa dipakai bersamaan")
        return 2

    do_db = settings.db_enabled and not args.jasper_only
    do_jasper = settings.jasper_enabled and not args.db_only
    if not do_db and not do_jasper:
        print("ERROR: tidak ada bagian yang aktif (cek BAK_DB_ENABLED / BAK_JASPER_ENABLED)")
        return 2

    if args.dry_run:
        _print_dry_run(settings, do_db=do_db, do_jasper=do_jasper)
        return 0

    output_dir = Path(settings.output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    _warn_low_disk(settings, output_dir)

    started = datetime.now().replace(microsecond=0)
    stamp = started.strftime("%Y%m%d_%H%M%S")
    staging = output_dir / f".staging_{stamp}"
    staging.mkdir(parents=True, exist_ok=True)

    results: list[JobResult] = []
    keystore_files: list[str] = []
    try:
        if do_db:
            results.append(run_db_dump(settings, staging / "openlab.dump", logger))
        else:
            results.append(JobResult(name="database", status="skipped", tool="pg_dump"))

        if do_jasper:
            jasper_result = run_jasper_export(settings, staging / "jasperserver.zip", logger)
            results.append(jasper_result)
            if jasper_result.ok:
                keystore_files = stage_keystore(settings, staging, logger)
        else:
            results.append(JobResult(name="jasper", status="skipped", tool="JasperReports export"))

        enabled = [r for r in results if r.status != "skipped"]
        ok_count = sum(1 for r in enabled if r.ok)
        if ok_count == len(enabled):
            status = "ok"
        elif ok_count == 0:
            status = "failed"
        else:
            status = "partial"

        finished = datetime.now().replace(microsecond=0)
        parts: dict[str, dict[str, object]] = {}
        for result in results:
            entry: dict[str, object] = {
                "status": result.status,
                "bytes": result.bytes,
                "sha256": result.sha256,
                "duration_sec": result.duration_sec,
                "tool": result.tool,
            }
            if result.file is not None:
                entry["file"] = result.file.name
            if result.error:
                entry["error"] = result.error
            if result.name == "database":
                entry["target"] = settings.db_target_summary()
            if result.name == "jasper":
                entry["home"] = str(settings.jasper_home)
            parts[result.name] = entry

        manifest = build_manifest(
            app_version=__version__,
            started_at=started,
            finished_at=finished,
            status=status,
            parts=parts,
            keystore_files=keystore_files,
        )

        print("=== openlab-backup ===")
        print(f"Started : {started.isoformat(sep=' ')}")
        for result in results:
            print(_job_summary_line(result))

        if status == "failed":
            print("ERROR: semua bagian gagal; bundle tidak dibuat")
            logger.error("backup.failed", parts=parts)
            return 1

        write_json(staging / MANIFEST_NAME, manifest)
        (staging / RESTORE_README_NAME).write_text(
            render_restore_readme(manifest), encoding="utf-8"
        )

        entries: list[Path] = [r.file for r in results if r.ok and r.file is not None]
        entries.extend(
            staging / name for name in keystore_files
        )
        entries.append(staging / MANIFEST_NAME)
        entries.append(staging / RESTORE_README_NAME)

        suffix = "" if status == "ok" else "_PARTIAL"
        bundle = output_dir / f"openlab_backup_{stamp}{suffix}.zip"
        create_bundle(staging, bundle, entries)
        digest = sha256_file(bundle)
        write_sha256_sidecar(bundle, digest)

        print(
            f"Bundle  : {bundle} ({_human_mb(bundle.stat().st_size)})"
            + ("" if status == "ok" else "  [PARTIAL]")
        )
        print(f"SHA256  : {digest}")
        logger.info(
            "backup.bundle_created",
            bundle=str(bundle),
            bytes=bundle.stat().st_size,
            sha256=digest,
            status=status,
        )

        if not args.no_cleanup:
            deleted = cleanup(
                output_dir,
                now=datetime.now(),
                retention_days=settings.retention_days,
                keep_min=settings.keep_min,
            )
            for path in deleted:
                print(f"Retensi : dihapus {path.name}")
                logger.info("backup.retention_deleted", file=str(path))

        return 0 if status == "ok" else 1
    finally:
        shutil.rmtree(staging, ignore_errors=True)


def _cmd_check(settings: Settings, env_file: Path, *, test_connect: bool, base_dir: Path) -> int:
    ok = True
    output_dir = Path(settings.output_dir)
    print("=== openlab-backup Runtime Check ===")
    print(f"python         : {sys.version.split()[0]} (frozen={is_frozen()})")
    print(f"env_file       : {env_file} ({'exists' if env_file.is_file() else 'missing'})")
    print(f"log_dir        : {settings.resolved_log_dir(base_dir)}")

    try:
        output_dir.mkdir(parents=True, exist_ok=True)
        print(f"output_dir     : {output_dir} (OK)")
    except OSError as exc:
        ok = False
        print(f"output_dir     : FAIL tidak bisa dibuat ({exc})")

    print(
        f"db_target      : {settings.db_target_summary()} "
        f"(password={'set' if settings.db_password.get_secret_value() else 'empty'})"
    )
    print(f"jasper_home    : {settings.jasper_home}")
    print(
        f"retention      : {settings.retention_days} hari (keep_min={settings.keep_min}) "
        f"min_free={settings.min_free_gb:.1f} GB"
    )

    try:
        free_gb = shutil.disk_usage(output_dir).free / 1024**3
        enough = free_gb >= settings.min_free_gb
        ok = ok and enough
        print(f"disk_free      : {free_gb:.1f} GB ({'OK' if enough else 'LOW'})")
    except OSError as exc:
        ok = False
        print(f"disk_free      : FAIL ({exc})")

    pg_dump = None
    if not settings.db_enabled:
        print("pg_dump        : disabled (BAK_DB_ENABLED=false)")
    else:
        pg_dump = settings.resolved_pg_dump()
        if pg_dump is None:
            ok = False
            print("pg_dump        : FAIL tidak ditemukan")
        else:
            try:
                completed = subprocess.run(
                    [str(pg_dump), "--version"], capture_output=True, text=True, timeout=30
                )
                print(
                    f"pg_dump        : {completed.stdout.strip() or completed.stderr.strip()} "
                    f"({pg_dump})"
                )
            except Exception as exc:  # noqa: BLE001 - diagnostic output
                ok = False
                print(f"pg_dump        : FAIL {exc}")

    if not settings.jasper_enabled:
        print("jasper         : disabled (BAK_JASPER_ENABLED=false)")
    else:
        java = settings.resolved_java()
        if java is None:
            ok = False
            print("java           : FAIL tidak ditemukan")
        else:
            try:
                completed = subprocess.run(
                    [str(java), "-version"], capture_output=True, text=True, timeout=30
                )
                line = (completed.stderr or completed.stdout).strip().splitlines()[0]
                print(f"java           : {line} ({java})")
            except Exception as exc:  # noqa: BLE001
                ok = False
                print(f"java           : FAIL {exc}")

        buildomatic = settings.buildomatic_dir
        lib_dir = buildomatic / "conf_source" / "ieCe" / "lib"
        if not buildomatic.is_dir() or not lib_dir.is_dir():
            ok = False
            print(f"buildomatic    : FAIL {buildomatic}")
        else:
            print(f"buildomatic    : OK ({buildomatic})")

        keystore_dir = settings.resolved_keystore_dir()
        keystore_found = [
            name for name in (".jrsks", ".jrsksp") if (keystore_dir / name).is_file()
        ]
        if settings.jasper_include_keystore and len(keystore_found) < 2:
            ok = False
            print(f"keystore       : FAIL {keystore_dir} (ditemukan: {keystore_found or 'none'})")
        else:
            print(f"keystore       : {keystore_dir} ({', '.join(keystore_found) or 'disabled'})")

    if test_connect:
        if not settings.db_enabled:
            print("connect.db     : skipped (database disabled)")
        elif pg_dump is None:
            ok = False
            print("connect.db     : FAIL pg_dump tidak tersedia")
        else:
            password = settings.db_password.get_secret_value()
            env = os.environ.copy()
            if password:
                env["PGPASSWORD"] = password
            env.setdefault("PGCONNECT_TIMEOUT", "15")
            command = [
                str(pg_dump),
                "-h",
                settings.db_host,
                "-p",
                str(settings.db_port),
                "-U",
                settings.db_user,
                "-d",
                settings.db_name,
                "--schema-only",
                "-t",
                "lis.test",
            ]
            try:
                completed = subprocess.run(
                    command,
                    env=env,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.PIPE,
                    text=True,
                    timeout=60,
                )
                if completed.returncode == 0:
                    print("connect.db     : OK")
                else:
                    ok = False
                    print(f"connect.db     : FAIL {completed.stderr.strip()[:300]}")
            except Exception as exc:  # noqa: BLE001
                ok = False
                print(f"connect.db     : FAIL {exc}")

    print("RESULT         : " + ("OK" if ok else "FAIL"))
    return 0 if ok else 1


def _cmd_list(settings: Settings) -> int:
    bundles = list_bundles(Path(settings.output_dir))
    print(f"=== Bundles in {settings.output_dir} ===")
    if not bundles:
        print("  (none)")
        return 0
    for bundle in bundles:
        try:
            manifest = read_manifest(bundle)
            parts = manifest.get("parts", {})
            part_bits = ", ".join(
                f"{name}={part.get('status', '?')}" for name, part in parts.items()
            )
            print(
                f"  - {bundle.name} | {manifest.get('status', '?')} | "
                f"{_human_mb(bundle.stat().st_size)} | {part_bits} | {manifest.get('finished_at', '?')}"
            )
        except (OSError, KeyError, zipfile.BadZipFile, json.JSONDecodeError) as exc:
            print(f"  - {bundle.name} | ERROR membaca manifest: {exc}")
    return 0


def _cmd_verify(bundle: Path) -> int:
    problems = verify_bundle(bundle)
    if not problems:
        print(f"OK: {bundle} utuh dan checksum cocok")
        return 0
    print(f"FAIL: {bundle}")
    for problem in problems:
        print(f"  - {problem}")
    return 1


def _cmd_cleanup(settings: Settings, days: int | None) -> int:
    deleted = cleanup(
        Path(settings.output_dir),
        now=datetime.now(),
        retention_days=days if days is not None else settings.retention_days,
        keep_min=settings.keep_min,
    )
    print(f"Deleted {len(deleted)} bundle(s) dari {settings.output_dir}")
    for path in deleted:
        print(f"  - {path.name}")
    return 0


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
        if args.command == "run":
            configure_logging(settings, base_dir=base_dir)
            return _cmd_run(settings, args)
        if args.command == "list":
            _configure_quiet_cli_logging()
            return _cmd_list(settings)
        if args.command == "verify":
            _configure_quiet_cli_logging()
            return _cmd_verify(args.bundle)
        if args.command == "cleanup":
            configure_logging(settings, base_dir=base_dir)
            return _cmd_cleanup(settings, args.days)
    except Exception as exc:  # noqa: BLE001 - top-level CLI guard
        traceback.print_exc()
        print(f"ERROR: {exc}")
        return 1

    parser.print_help()
    return 1