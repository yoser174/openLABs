"""PostgreSQL dump job (pg_dump custom format)."""

from __future__ import annotations

import os
import subprocess
import time
from pathlib import Path

import structlog

from openlab_backup.config import Settings
from openlab_backup.jobs.base import JobResult, redact, tail
from openlab_backup.manifest import sha256_file


def build_dump_command(settings: Settings, pg_dump: Path, dest: Path) -> list[str]:
    return [
        str(pg_dump),
        "-h",
        settings.db_host,
        "-p",
        str(settings.db_port),
        "-U",
        settings.db_user,
        "-w",
        "-Fc",
        "-Z",
        str(settings.db_compression_level),
        "-d",
        settings.db_name,
        "-f",
        str(dest),
    ]


def _tool_version(pg_dump: Path) -> str:
    try:
        completed = subprocess.run(
            [str(pg_dump), "--version"],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
        return (completed.stdout or completed.stderr).strip().splitlines()[0]
    except (OSError, subprocess.SubprocessError, IndexError):
        return "pg_dump (unknown version)"


def run_db_dump(
    settings: Settings,
    dest: Path,
    logger: structlog.stdlib.BoundLogger,
) -> JobResult:
    tool = "pg_dump"
    if not settings.db_enabled:
        return JobResult(name="database", status="skipped", tool=tool)

    pg_dump = settings.resolved_pg_dump()
    if pg_dump is None:
        return JobResult(
            name="database",
            status="failed",
            tool=tool,
            error="pg_dump tidak ditemukan; set BAK_PG_DUMP atau tambahkan PostgreSQL\\18\\bin ke PATH",
        )

    tool = _tool_version(pg_dump)
    dest.parent.mkdir(parents=True, exist_ok=True)
    password = settings.db_password.get_secret_value()
    env = os.environ.copy()
    if password:
        env["PGPASSWORD"] = password
    env.setdefault("PGCONNECT_TIMEOUT", "15")

    command = build_dump_command(settings, pg_dump, dest)
    logger.info(
        "db_dump.start",
        target=settings.db_target_summary(),
        pg_dump=str(pg_dump),
        dest=str(dest),
    )
    started = time.monotonic()
    duration = 0.0
    try:
        completed = subprocess.run(
            command,
            env=env,
            capture_output=True,
            text=True,
            timeout=settings.db_timeout_sec,
            check=False,
        )
        duration = time.monotonic() - started
        if completed.returncode != 0:
            dest.unlink(missing_ok=True)
            message = tail(completed.stderr or completed.stdout)
            message = redact(message, password)
            logger.error("db_dump.failed", returncode=completed.returncode, error=message)
            return JobResult(
                name="database",
                status="failed",
                tool=tool,
                duration_sec=round(duration, 2),
                error=f"pg_dump exit {completed.returncode}: {message}",
            )
    except subprocess.TimeoutExpired:
        dest.unlink(missing_ok=True)
        duration = time.monotonic() - started
        message = f"pg_dump timeout setelah {settings.db_timeout_sec}s"
        logger.error("db_dump.timeout", timeout_sec=settings.db_timeout_sec)
        return JobResult(
            name="database",
            status="failed",
            tool=tool,
            duration_sec=round(duration, 2),
            error=message,
        )
    except OSError as exc:
        dest.unlink(missing_ok=True)
        duration = time.monotonic() - started
        logger.error("db_dump.error", error=str(exc))
        return JobResult(
            name="database",
            status="failed",
            tool=tool,
            duration_sec=round(duration, 2),
            error=str(exc),
        )

    if not dest.is_file() or dest.stat().st_size == 0:
        dest.unlink(missing_ok=True)
        logger.error("db_dump.empty")
        return JobResult(
            name="database",
            status="failed",
            tool=tool,
            duration_sec=round(duration, 2),
            error="pg_dump selesai tetapi file dump kosong/tidak ada",
        )

    size = dest.stat().st_size
    digest = sha256_file(dest)
    logger.info("db_dump.ok", bytes=size, sha256=digest, duration_sec=round(duration, 2))
    return JobResult(
        name="database",
        status="ok",
        file=dest,
        bytes=size,
        sha256=digest,
        duration_sec=round(duration, 2),
        tool=tool,
    )