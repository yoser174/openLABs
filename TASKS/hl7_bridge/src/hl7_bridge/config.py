"""Application configuration loaded from environment variables and ``.env``."""

from __future__ import annotations

import re
import sys
from datetime import datetime
from pathlib import Path
from typing import Literal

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
    """Typed settings for SIMRS, OpenLab PostgreSQL, Cobas Infinity MLLP, and workers."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="HL7_",
        case_sensitive=False,
        extra="ignore",
    )

    # --- Source: SIMRS Bridging PostgreSQL DB ---
    simrs_db_url: SecretStr | None = None
    simrs_host: str = "127.0.0.1"
    simrs_port: int = Field(default=5432, ge=1, le=65535)
    simrs_db: str = "bridging_lis"
    simrs_user: str = "user_lis"
    simrs_password: SecretStr = SecretStr("")
    simrs_schema: str = "bridging_lis"
    simrs_cancel_table: str = "ordered_item"

    # --- Target: OpenLab PostgreSQL DB ---
    openlab_db_url: SecretStr | None = None
    openlab_host: str = "127.0.0.1"
    openlab_port: int = Field(default=5433, ge=1, le=65535)
    openlab_db: str = "openlab"
    openlab_user: str = "lis_app"
    openlab_password: SecretStr = SecretStr("")
    openlab_schema: str = "lis"

    # --- Cobas Infinity MLLP TCP Endpoints ---
    infinity_enabled: bool = True
    infinity_host: str = "127.0.0.1"
    infinity_order_port: int = Field(default=5601, ge=1, le=65535)
    infinity_cancel_port: int = Field(default=5603, ge=1, le=65535)
    mllp_timeout_seconds: float = Field(default=10.0, gt=0.0)
    mllp_require_ack: bool = True
    mllp_encoding: str = "utf-8"

    # --- Transport & File-Drop Outbox ---
    transport: Literal["mllp", "file", "both"] = "mllp"
    outbox_dir: Path = Path("hl7_outbox")
    outbox_encoding: str = "utf-8"
    outbox_filename_template: str = "{order_key}_{control_code}.hl7"
    orm_sending_app: str = "SIMRS"
    orm_sending_facility: str = "FATMAWATI"
    orm_receiving_app: str = "LAB"
    orm_receiving_facility: str = "LAB"
    orm_pv1_patient_class: str = "I"
    orm_pv1_admit_source: str = "ER"

    # --- Worker & Tuning ---
    poll_interval_order_sec: float = Field(default=5.0, ge=0.2)
    poll_interval_cancel_sec: float = Field(default=10.0, ge=0.2)
    batch_size: int = Field(default=100, ge=1, le=2000)
    validator_cache_ttl_sec: int = Field(default=300, ge=1)
    heartbeat_interval_sec: int = Field(default=300, ge=10)
    max_retry_attempts: int = Field(default=5, ge=1, le=100)
    include_cara_bayar_in_orc: bool = True
    initial_watermark: datetime = datetime(2026, 1, 1, 0, 0, 0)
    enable_pg_listen: bool = True
    idle_safety_recheck_sec: float = Field(default=60.0, ge=5.0)
    watermark_lookback_sec: int = Field(default=300, ge=0)
    lookback_interval_sec: float = Field(default=15.0, ge=1.0)
    pg_prepare_threshold: int = Field(default=1, ge=0)

    # --- Logging ---
    log_dir: Path = Path("logs")
    log_level: str = "INFO"
    log_json: bool = False
    log_json_file: bool = True
    log_hl7_payloads: bool = False
    log_max_bytes: int = Field(default=5 * 1024 * 1024, ge=1024)
    log_backup_count: int = Field(default=7, ge=1, le=365)

    @field_validator("simrs_schema", "openlab_schema", "simrs_cancel_table")
    @classmethod
    def _validate_schema_name(cls, value: str) -> str:
        cleaned = value.strip()
        if not _VALID_SCHEMA_RE.match(cleaned):
            raise ValueError(f"Invalid PostgreSQL identifier: {value!r}")
        return cleaned

    @field_validator("log_level")
    @classmethod
    def _normalize_log_level(cls, value: str) -> str:
        return value.strip().upper()

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        """Resolve relative ``log_dir`` against ``base_dir`` or :func:`runtime_base_dir`."""
        if self.log_dir.is_absolute():
            return self.log_dir
        root = base_dir if base_dir is not None else runtime_base_dir()
        return root / self.log_dir

    def resolved_outbox_dir(self, base_dir: Path | None = None) -> Path:
        """Resolve relative ``outbox_dir`` against ``base_dir`` or :func:`runtime_base_dir`."""
        if self.outbox_dir.is_absolute():
            return self.outbox_dir
        root = base_dir if base_dir is not None else runtime_base_dir()
        return root / self.outbox_dir

    @property
    def file_outbox_enabled(self) -> bool:
        """True when ORM^O01 files should be written to the outbox folder."""
        return self.transport in ("file", "both")

    @property
    def mllp_active(self) -> bool:
        """True when MLLP TCP send to Infinity should run (transport + legacy enable flag)."""
        return self.transport in ("mllp", "both") and self.infinity_enabled

    @property
    def bridge_active(self) -> bool:
        """True when any outbound transport is active."""
        return self.mllp_active or self.file_outbox_enabled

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
