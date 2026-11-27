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
_VALID_SAMPLE_TOKEN_RE = re.compile(r"^[a-zA-Z0-9_\-]+$")
CursorMode = Literal["ts_datetime", "val_datetime"]
IndexDateColumn = Literal["RegisterDate", "ValueResultDate", "none"]
ParamMode = Literal["auto", "odbc", "varchar", "inline"]
TsFormat = Literal["auto", "compact", "iso"]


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
    """Typed settings for read-only Cobas Infinity ODBC, OpenLab PostgreSQL, and worker."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="INF_",
        case_sensitive=False,
        extra="ignore",
    )

    # --- Source: Roche Cobas Infinity ODBC (Strictly Read-Only) ---
    infinity_connection_string: SecretStr | None = None
    infinity_dsn: str = "infinity"
    infinity_driver: str = "InterSystems ODBC"
    infinity_host: str = "127.0.0.1"
    infinity_port: int = Field(default=1972, ge=1, le=65535)
    infinity_database: str = "ACB"
    infinity_user: str = "_SYSTEM"
    infinity_password: SecretStr = SecretStr("")
    infinity_connect_timeout_sec: int = Field(default=10, ge=1, le=120)
    infinity_query_timeout_sec: int = Field(default=30, ge=1, le=300)
    infinity_nolock: bool = True
    infinity_noindex_hints: bool = True
    infinity_param_mode: ParamMode = "auto"
    infinity_ts_format: TsFormat = "auto"

    # --- Target: OpenLab PostgreSQL DB ---
    openlab_db_url: SecretStr | None = None
    openlab_host: str = "127.0.0.1"
    openlab_port: int = Field(default=5433, ge=1, le=65535)
    openlab_db: str = "openlab"
    openlab_user: str = "lis_app"
    openlab_password: SecretStr = SecretStr("")
    openlab_schema: str = "lis"

    # --- Business Filters & Demographics ---
    report_id: int = Field(default=10, ge=1)
    sample_id_prefixes: str = "31"
    excluded_sample_ids: str = "312510200215"
    require_demographic_filter: bool = True
    demographic_doctor_id: str = "115"
    demographic_filter_id: str = "116"
    demographic_order_number_id: str = "123"
    demographic_visit_number_id: str = "124"
    default_status_send: str = "0"

    # --- Cursor & Worker Tuning ---
    cursor_mode: CursorMode = "ts_datetime"
    index_date_column: IndexDateColumn = "RegisterDate"
    index_lookback_days: int = Field(default=7, ge=0, le=365)
    index_window_days: int = Field(default=7, ge=0, le=365)
    stream_name: str = "infinity_results"
    initial_watermark: datetime = datetime(2026, 1, 1, 0, 0, 0)
    batch_size: int = Field(default=500, ge=1, le=5000)
    enrichment_chunk_size: int = Field(default=200, ge=1, le=1000)
    poll_interval_sec: float = Field(default=5.0, ge=0.2)
    backlog_pause_ms: int = Field(default=150, ge=0, le=5000)
    error_backoff_base_sec: float = Field(default=5.0, ge=0.5)
    error_backoff_max_sec: float = Field(default=60.0, ge=1.0)
    catalog_cache_ttl_sec: int = Field(default=600, ge=10)
    catalog_refresh_cooldown_sec: int = Field(default=60, ge=1)
    heartbeat_interval_sec: int = Field(default=300, ge=10)
    pg_prepare_threshold: int = Field(default=1, ge=0)

    # --- Logging ---
    log_dir: Path = Path("logs")
    log_level: str = "INFO"
    log_json: bool = False
    log_max_bytes: int = Field(default=20 * 1024 * 1024, ge=1024)
    log_backup_count: int = Field(default=14, ge=1, le=365)

    @field_validator("openlab_schema", "stream_name")
    @classmethod
    def _validate_identifier(cls, value: str) -> str:
        cleaned = value.strip()
        if not _VALID_SCHEMA_RE.match(cleaned):
            raise ValueError(f"Invalid identifier: {value!r}")
        return cleaned

    @field_validator("log_level")
    @classmethod
    def _normalize_log_level(cls, value: str) -> str:
        return value.strip().upper()

    @field_validator("sample_id_prefixes", "excluded_sample_ids")
    @classmethod
    def _validate_comma_tokens(cls, value: str) -> str:
        tokens = [t.strip() for t in value.split(",") if t.strip()]
        for tok in tokens:
            if not _VALID_SAMPLE_TOKEN_RE.match(tok):
                raise ValueError(f"Invalid sample token {tok!r}; only alphanumeric, '-', '_' allowed.")
        return ",".join(tokens)

    def parsed_sample_id_prefixes(self) -> tuple[str, ...]:
        """Return tuple of configured SampleID prefix filters."""
        return tuple(t.strip() for t in self.sample_id_prefixes.split(",") if t.strip())

    def parsed_excluded_sample_ids(self) -> tuple[str, ...]:
        """Return tuple of excluded SampleID values."""
        return tuple(t.strip() for t in self.excluded_sample_ids.split(",") if t.strip())

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        """Resolve relative ``log_dir`` against ``base_dir`` or :func:`runtime_base_dir`."""
        if self.log_dir.is_absolute():
            return self.log_dir
        root = base_dir if base_dir is not None else runtime_base_dir()
        return root / self.log_dir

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

    def resolved_infinity_connection_string(self) -> str:
        """Build ODBC connection string for Cobas Infinity (DSN or DSN-less)."""
        if (
            self.infinity_connection_string is not None
            and self.infinity_connection_string.get_secret_value().strip()
        ):
            return self.infinity_connection_string.get_secret_value().strip()

        pwd = self.infinity_password.get_secret_value()
        dsn = self.infinity_dsn.strip()
        if dsn:
            parts = [f"DSN={dsn}"]
            if self.infinity_database.strip():
                parts.append(f"DATABASE={self.infinity_database.strip()}")
            if self.infinity_port:
                parts.append(f"PORT={self.infinity_port}")
            if self.infinity_user.strip():
                parts.append(f"UID={self.infinity_user.strip()}")
            if pwd:
                parts.append(f"PWD={pwd}")
            return ";".join(parts)

        parts = [
            f"DRIVER={{{self.infinity_driver.strip()}}}",
            f"SERVER={self.infinity_host.strip()}",
            f"PORT={self.infinity_port}",
            f"DATABASE={self.infinity_database.strip()}",
        ]
        if self.infinity_user.strip():
            parts.append(f"UID={self.infinity_user.strip()}")
        if pwd:
            parts.append(f"PWD={pwd}")
        return ";".join(parts)

    def infinity_target_summary(self) -> str:
        """Return non-sensitive display summary for logs and ``check`` CLI."""
        if (
            self.infinity_connection_string is not None
            and self.infinity_connection_string.get_secret_value().strip()
        ):
            return "custom_connection_string (read-only)"
        if self.infinity_dsn.strip():
            return (
                f"dsn={self.infinity_dsn.strip()} "
                f"db={self.infinity_database.strip()} "
                f"port={self.infinity_port} (read-only)"
            )
        return (
            f"driver={self.infinity_driver.strip()} "
            f"{self.infinity_host.strip()}:{self.infinity_port}/{self.infinity_database.strip()} "
            f"(read-only)"
        )
