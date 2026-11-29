"""Configuration (env prefix ``BAK_``) for the OpenLABs backup task."""

from __future__ import annotations

import os
import re
import shutil
import sys
from pathlib import Path

from pydantic import Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_VALID_DB_NAME_RE = re.compile(r"^[A-Za-z0-9_\-]+$")
_DEFAULT_JASPER_HOME = Path(r"D:\Jaspersoft\jasperreports-server-cp-8.0.0")
_DEFAULT_OUTPUT_DIR = Path(r"D:\backup\openlabs")


def is_frozen() -> bool:
    """Return True when running inside a frozen bundle (e.g. PyInstaller)."""
    return bool(getattr(sys, "frozen", False))


def runtime_base_dir() -> Path:
    """Return the base directory for runtime files (executable dir when frozen, else CWD)."""
    if is_frozen():
        return Path(sys.executable).resolve().parent
    return Path.cwd()


def resolve_env_file(explicit: Path | None = None) -> Path:
    """Resolve ``.env`` path: explicit path -> CWD -> executable dir (when frozen) -> base dir."""
    if explicit is not None:
        return explicit

    cwd_env = Path.cwd() / ".env"
    if cwd_env.is_file():
        return cwd_env

    if is_frozen():
        exe_env = Path(sys.executable).resolve().parent / ".env"
        if exe_env.is_file():
            return exe_env

    return runtime_base_dir() / ".env"


def _unescape_java_property(value: str) -> str:
    """Decode Java property escapes such as ``C\\:\\\\Users`` into ``C:\\Users``."""
    out: list[str] = []
    index = 0
    while index < len(value):
        char = value[index]
        if char == "\\" and index + 1 < len(value):
            out.append(value[index + 1])
            index += 2
            continue
        out.append(char)
        index += 1
    return "".join(out).strip()


class Settings(BaseSettings):
    """Typed settings for the database dump and JasperReports Server export."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="BAK_",
        case_sensitive=False,
        extra="ignore",
    )

    # --- PostgreSQL dump ---
    db_enabled: bool = True
    db_host: str = "127.0.0.1"
    db_port: int = Field(default=5433, ge=1, le=65535)
    db_name: str = "openlab"
    db_user: str = "postgres"
    db_password: SecretStr = SecretStr("")
    db_timeout_sec: int = Field(default=3600, ge=30, le=86400)
    db_compression_level: int = Field(default=6, ge=0, le=9)
    pg_dump_path: Path | None = None

    # --- JasperReports Server export ---
    jasper_enabled: bool = True
    jasper_home: Path = _DEFAULT_JASPER_HOME
    java_path: Path | None = None
    jasper_timeout_sec: int = Field(default=1800, ge=60, le=86400)
    jasper_include_keystore: bool = True
    jasper_keystore_dir: Path | None = None

    # --- Output ---
    output_dir: Path = _DEFAULT_OUTPUT_DIR
    retention_days: int = Field(default=14, ge=1, le=3650)
    keep_min: int = Field(default=1, ge=1, le=1000)
    min_free_gb: float = Field(default=2.0, ge=0, le=100000)

    # --- Logging ---
    log_dir: Path = Path("logs")
    log_level: str = "INFO"
    log_json: bool = False
    log_max_bytes: int = Field(default=20 * 1024 * 1024, ge=1024)
    log_backup_count: int = Field(default=14, ge=1, le=365)

    @field_validator("db_name")
    @classmethod
    def _validate_db_name(cls, value: str) -> str:
        cleaned = value.strip()
        if not _VALID_DB_NAME_RE.match(cleaned):
            raise ValueError(f"Invalid database name: {value!r}")
        return cleaned

    @field_validator("log_level")
    @classmethod
    def _normalize_log_level(cls, value: str) -> str:
        return value.strip().upper()

    @property
    def buildomatic_dir(self) -> Path:
        return self.jasper_home / "buildomatic"

    def resolved_pg_dump(self) -> Path | None:
        candidates: list[Path] = []
        if self.pg_dump_path is not None:
            candidates.append(self.pg_dump_path)
        program_files = os.environ.get("ProgramFiles", r"C:\Program Files")
        candidates.extend(
            [
                Path(program_files) / "PostgreSQL" / "18" / "bin" / "pg_dump.exe",
                Path(r"D:\Program Files\PostgreSQL\18\bin\pg_dump.exe"),
                Path(r"C:\Program Files\PostgreSQL\18\bin\pg_dump.exe"),
            ]
        )
        for candidate in candidates:
            if candidate.is_file():
                return candidate
        found = shutil.which("pg_dump")
        return Path(found) if found else None

    def resolved_java(self) -> Path | None:
        if self.java_path is not None and self.java_path.is_file():
            return self.java_path
        bundled = self.jasper_home / "java" / "bin" / ("java.exe" if os.name == "nt" else "java")
        if bundled.is_file():
            return bundled
        java_home = os.environ.get("JAVA_HOME")
        if java_home:
            candidate = Path(java_home) / "bin" / ("java.exe" if os.name == "nt" else "java")
            if candidate.is_file():
                return candidate
        found = shutil.which("java")
        return Path(found) if found else None

    def resolved_keystore_dir(self) -> Path:
        if self.jasper_keystore_dir is not None:
            return self.jasper_keystore_dir
        props = self.buildomatic_dir / "build_conf" / "default" / "keystore.init.properties"
        if props.is_file():
            try:
                for line in props.read_text(encoding="utf-8", errors="replace").splitlines():
                    stripped = line.strip()
                    if stripped.startswith("ks="):
                        return Path(_unescape_java_property(stripped[3:]))
            except OSError:
                pass
        return Path.home()

    def db_target_summary(self) -> str:
        """Return a password-free target description for logs and reports."""
        return f"{self.db_host}:{self.db_port}/{self.db_name}"

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        if self.log_dir.is_absolute():
            return self.log_dir
        root = base_dir if base_dir is not None else runtime_base_dir()
        return root / self.log_dir