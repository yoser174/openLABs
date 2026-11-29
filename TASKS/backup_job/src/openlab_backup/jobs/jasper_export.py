"""JasperReports Server repository export job."""

from __future__ import annotations

import os
import shutil
import subprocess
import time
import zipfile
from pathlib import Path

import structlog

from openlab_backup.config import Settings
from openlab_backup.jobs.base import JobResult, tail
from openlab_backup.manifest import KEYSTORE_DIR_NAME, sha256_file

_EXPORT_CLASS = "com.jaspersoft.jasperserver.export.ExportCommand"
_KEYSTORE_FILES = (".jrsks", ".jrsksp")


def build_export_command(java: Path, dest: Path) -> list[str]:
    classpath = os.pathsep.join(
        ["conf_source/ieCe", "build_conf/default", "conf_source/ieCe/lib/*", "."]
    )
    return [
        str(java),
        "-cp",
        classpath,
        "-Xms128m",
        "-Xmx512m",
        "-Dfile.encoding=UTF-8",
        _EXPORT_CLASS,
        "export",
        "--output-zip",
        str(dest),
        "--everything",
    ]


def _tool_version(java: Path) -> str:
    try:
        completed = subprocess.run(
            [str(java), "-version"],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
        first_line = (completed.stderr or completed.stdout).strip().splitlines()[0]
        return f"{first_line} ({java})"
    except (OSError, subprocess.SubprocessError, IndexError):
        return f"java (unknown version) ({java})"


def stage_keystore(
    settings: Settings,
    staging_dir: Path,
    logger: structlog.stdlib.BoundLogger,
) -> list[str]:
    """Copy the JRS keystore into staging so the backup is restorable on a fresh server."""
    if not settings.jasper_include_keystore:
        return []

    source_dir = settings.resolved_keystore_dir()
    target_dir = staging_dir / KEYSTORE_DIR_NAME
    copied: list[str] = []
    for name in _KEYSTORE_FILES:
        source = source_dir / name
        if not source.is_file():
            continue
        target_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target_dir / name)
        copied.append(f"{KEYSTORE_DIR_NAME}/{name}")

    if not copied:
        logger.warning(
            "jasper_export.keystore_missing",
            keystore_dir=str(source_dir),
            hint="set BAK_JASPER_KEYSTORE_DIR atau BAK_JASPER_INCLUDE_KEYSTORE=false",
        )
    return copied


def run_jasper_export(
    settings: Settings,
    dest: Path,
    logger: structlog.stdlib.BoundLogger,
) -> JobResult:
    tool = "JasperReports Server export --everything"
    if not settings.jasper_enabled:
        return JobResult(name="jasper", status="skipped", tool=tool)

    java = settings.resolved_java()
    if java is None:
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            error="java tidak ditemukan; set BAK_JAVA_PATH atau JAVA_HOME",
        )

    buildomatic = settings.buildomatic_dir
    if not buildomatic.is_dir():
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            error=f"buildomatic tidak ditemukan: {buildomatic} (cek BAK_JASPER_HOME)",
        )
    if not (buildomatic / "conf_source" / "ieCe" / "lib").is_dir():
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            error=f"classpath JRS tidak lengkap: {buildomatic / 'conf_source' / 'ieCe' / 'lib'}",
        )

    tool = _tool_version(java)
    dest.parent.mkdir(parents=True, exist_ok=True)
    command = build_export_command(java, dest)
    logger.info("jasper_export.start", home=str(settings.jasper_home), dest=str(dest))
    started = time.monotonic()
    try:
        completed = subprocess.run(
            command,
            cwd=str(buildomatic),
            capture_output=True,
            text=True,
            timeout=settings.jasper_timeout_sec,
            check=False,
        )
        duration = time.monotonic() - started
        if completed.returncode != 0:
            dest.unlink(missing_ok=True)
            message = tail(completed.stderr or completed.stdout)
            logger.error("jasper_export.failed", returncode=completed.returncode, error=message)
            return JobResult(
                name="jasper",
                status="failed",
                tool=tool,
                duration_sec=round(duration, 2),
                error=f"export exit {completed.returncode}: {message}",
            )
    except subprocess.TimeoutExpired:
        dest.unlink(missing_ok=True)
        duration = time.monotonic() - started
        logger.error("jasper_export.timeout", timeout_sec=settings.jasper_timeout_sec)
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            duration_sec=round(duration, 2),
            error=f"export timeout setelah {settings.jasper_timeout_sec}s",
        )
    except OSError as exc:
        dest.unlink(missing_ok=True)
        duration = time.monotonic() - started
        logger.error("jasper_export.error", error=str(exc))
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            duration_sec=round(duration, 2),
            error=str(exc),
        )

    try:
        with zipfile.ZipFile(dest) as archive:
            bad_member = archive.testzip()
            names = set(archive.namelist())
        if bad_member is not None:
            raise zipfile.BadZipFile(f"member rusak: {bad_member}")
        if "index.xml" not in names:
            raise zipfile.BadZipFile("index.xml tidak ada")
    except (zipfile.BadZipFile, OSError) as exc:
        dest.unlink(missing_ok=True)
        logger.error("jasper_export.invalid_zip", error=str(exc))
        return JobResult(
            name="jasper",
            status="failed",
            tool=tool,
            duration_sec=round(time.monotonic() - started, 2),
            error=f"export bukan zip repository yang valid: {exc}",
        )

    size = dest.stat().st_size
    digest = sha256_file(dest)
    logger.info("jasper_export.ok", bytes=size, sha256=digest, duration_sec=round(duration, 2))
    return JobResult(
        name="jasper",
        status="ok",
        file=dest,
        bytes=size,
        sha256=digest,
        duration_sec=round(duration, 2),
        tool=tool,
    )