"""Konfigurasi task simrs_master_sync (env prefix ``MST_``)."""

from __future__ import annotations

import re
import sys
from datetime import datetime, timedelta
from pathlib import Path

from pydantic import Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import URL

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def is_frozen() -> bool:
    """Return True when running inside a frozen bundle (e.g. PyInstaller)."""
    return bool(getattr(sys, "frozen", False))


def runtime_base_dir() -> Path:
    """Return the base directory for runtime files (executable dir when frozen, else CWD)."""
    if is_frozen():
        return Path(sys.executable).resolve().parent
    return Path.cwd()


def bundle_dir() -> Path | None:
    """Return the unpacked PyInstaller bundle directory (``sys._MEIPASS``) when frozen."""
    if is_frozen() and hasattr(sys, "_MEIPASS"):
        return Path(getattr(sys, "_MEIPASS"))
    return None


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


class Settings(BaseSettings):
    """Typed settings for the read-only SIMRS recap and the OpenLab master target."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="MST_",
        case_sensitive=False,
        extra="ignore",
    )

    # --- Source: SIMRS Bridging PostgreSQL DB (read-only) ---
    simrs_db_url: SecretStr | None = None
    simrs_host: str = "127.0.0.1"
    simrs_port: int = Field(default=5432, ge=1, le=65535)
    simrs_db: str = "bridging_lis"
    simrs_user: str = "user_lis"
    simrs_password: SecretStr = SecretStr("")
    simrs_schema: str = "bridging_lis"

    # --- Target: OpenLab PostgreSQL DB (master tables) ---
    openlab_db_url: SecretStr | None = None
    openlab_host: str = "127.0.0.1"
    openlab_port: int = Field(default=5433, ge=1, le=65535)
    openlab_db: str = "openlab"
    openlab_user: str = "lis_app"
    openlab_password: SecretStr = SecretStr("")
    openlab_schema: str = "lis"

    # --- Recap & tuning ---
    recap_days: int = Field(default=365, ge=0)
    statement_timeout_sec: int = Field(default=300, ge=5)
    batch_size: int = Field(default=500, ge=1, le=5000)

    # --- Logging ---
    log_dir: Path = Path("logs")
    log_level: str = "INFO"

    @field_validator("simrs_schema", "openlab_schema")
    @classmethod
    def _validate_schema_name(cls, value: str) -> str:
        cleaned = value.strip()
        if not _VALID_SCHEMA_RE.match(cleaned):
            raise ValueError(f"Invalid schema name: {value!r}")
        return cleaned

    def resolved_simrs_url(self) -> URL | str:
        """Build SQLAlchemy URL for the SIMRS bridging PostgreSQL database."""
        if self.simrs_db_url is not None and self.simrs_db_url.get_secret_value().strip():
            return self.simrs_db_url.get_secret_value().strip()

        return URL.create(
            drivername="postgresql+psycopg",
            username=self.simrs_user,
            password=self.simrs_password.get_secret_value(),
            host=self.simrs_host,
            port=self.simrs_port,
            database=self.simrs_db,
        )

    def resolved_openlab_url(self) -> URL | str:
        """Build SQLAlchemy URL for the OpenLab PostgreSQL database."""
        if self.openlab_db_url is not None and self.openlab_db_url.get_secret_value().strip():
            return self.openlab_db_url.get_secret_value().strip()

        return URL.create(
            drivername="postgresql+psycopg",
            username=self.openlab_user,
            password=self.openlab_password.get_secret_value(),
            host=self.openlab_host,
            port=self.openlab_port,
            database=self.openlab_db,
        )

    def recap_since(self) -> datetime | None:
        """Return lower bound for the recap window, or None when ``recap_days = 0`` (all history)."""
        if self.recap_days == 0:
            return None
        return datetime.now() - timedelta(days=self.recap_days)

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        """Resolve ``log_dir`` against ``base_dir`` when it is a relative path."""
        base = Path(base_dir) if base_dir is not None else runtime_base_dir()
        return self.log_dir if self.log_dir.is_absolute() else base / self.log_dir
