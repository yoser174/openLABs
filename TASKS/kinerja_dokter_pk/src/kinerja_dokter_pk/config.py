"""Typed Pydantic configuration with frozen PyInstaller path helpers."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path
from typing import Literal

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import URL

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")
ParamMode = Literal["auto", "odbc", "varchar", "inline"]
TsFormatMode = Literal["auto", "compact", "iso"]
OrderSourceMode = Literal["worklist", "simrs", "worklist_then_simrs"]
ScheduleMode = Literal["daily", "interval"]


def is_frozen() -> bool:
    """Return True when packaged via PyInstaller."""
    return bool(getattr(sys, "frozen", False))


def bundle_dir() -> Path | None:
    """Return PyInstaller temporary extraction root if frozen."""
    meipass = getattr(sys, "_MEIPASS", None)
    return Path(meipass) if meipass else None


def runtime_base_dir() -> Path:
    """Return directory containing executable (frozen) or current working directory."""
    if is_frozen():
        return Path(sys.executable).resolve().parent
    return Path.cwd().resolve()


def resolve_env_file(explicit: Path | None = None) -> Path:
    """Locate ``.env`` next to executable first when frozen, else current working dir."""
    if explicit is not None:
        return explicit.expanduser().resolve()
    env_override = os.environ.get("KDP_ENV_FILE")
    if env_override:
        return Path(env_override).expanduser().resolve()
    cwd_env = Path.cwd() / ".env"
    if is_frozen():
        exe_env = Path(sys.executable).resolve().parent / ".env"
        if exe_env.is_file():
            return exe_env
    return cwd_env


def _normalize_pg_url(raw_url: str) -> str:
    url = (raw_url or "").strip()
    if url.startswith("postgresql+psycopg2://"):
        url = "postgresql+psycopg://" + url[len("postgresql+psycopg2://") :]
    elif url.startswith("postgresql://"):
        url = "postgresql+psycopg://" + url[len("postgresql://") :]
    elif url.startswith("postgres://"):
        url = "postgresql+psycopg://" + url[len("postgres://") :]
    if "mysql" in url.lower() or "pymysql" in url.lower():
        raise ValueError("MySQL targets are no longer supported; configure PostgreSQL.")
    return url


class Settings(BaseSettings):
    """Runtime settings for Kinerja Dokter PK synchronization."""

    model_config = SettingsConfigDict(
        env_prefix="KDP_",
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    # Cobas Infinity (strictly read-only ODBC)
    infinity_dsn: str = "infinity"
    infinity_driver: str = "InterSystems ODBC"
    infinity_host: str = "127.0.0.1"
    infinity_port: int = Field(default=1972, ge=1, le=65535)
    infinity_database: str = "ACB"
    infinity_user: str = "_SYSTEM"
    infinity_password: str = ""
    infinity_connection_string: str = ""
    infinity_connect_timeout_sec: int = Field(default=10, ge=1, le=120)
    infinity_query_timeout_sec: int = Field(default=30, ge=1, le=600)
    infinity_nolock: bool = True
    infinity_noindex_hints: bool = True
    infinity_param_mode: ParamMode = "auto"
    infinity_ts_format: TsFormatMode = "auto"

    # Source 2: Order timestamps (OpenLab worklist by default; SIMRS bridging_lis opt-in)
    order_source: OrderSourceMode = "worklist"
    simrs_enabled: bool = False
    simrs_host: str = "127.0.0.1"
    simrs_port: int = Field(default=5432, ge=1, le=65535)
    simrs_db: str = "bridging_lis"
    simrs_user: str = "user_lis"
    simrs_password: str = ""
    simrs_schema: str = "bridging_lis"
    simrs_db_url: str = ""

    # Target: OpenLab PostgreSQL (lis.tlyn_hsl_lab)
    openlab_host: str = "127.0.0.1"
    openlab_port: int = Field(default=5433, ge=1, le=65535)
    openlab_db: str = "openlab"
    openlab_user: str = "lis_app"
    openlab_password: str = ""
    openlab_schema: str = "lis"
    openlab_db_url: str = ""

    # Business filter & demographic settings
    demographic_doctor_id: str = "115"
    demographic_req_ids: str = "123,124"
    excluded_sample_prefixes: str = "0122,0522,0123,0523"
    skip_missing_simrs: bool = True
    skip_missing_order: bool | None = None
    default_send_status: int = 1
    default_send_status_2: int = 1

    # Cursor, watermark, schedule, and worker tuning
    stream_name: str = "kinerja_dokter_pk"
    initial_watermark: str = "ytd"
    # Mikrobiologi (MK): validations from tmicOrderTestsTS, same target table.
    # Disabled by default until the Infinity query is verified on the server.
    mk_enabled: bool = False
    mk_stream_name: str = "kinerja_dokter_mk"
    mk_initial_watermark: str = "ytd"
    index_lookback_days: int = Field(default=14, ge=0, le=365)
    index_window_days: int = Field(default=7, ge=0, le=365)
    batch_size: int = Field(default=500, ge=10, le=5000)
    demo_chunk_size: int = Field(default=200, ge=20, le=1000)
    worklist_chunk_size: int = Field(default=1000, ge=50, le=5000)
    simrs_chunk_size: int = Field(default=1000, ge=50, le=5000)
    schedule_mode: ScheduleMode = "daily"
    schedule_time: str = "00:00"
    run_on_start: bool = False
    daily_max_retries: int = Field(default=5, ge=1, le=20)
    poll_interval_sec: float = Field(default=10.0, ge=0.5, le=3600.0)
    backlog_pause_ms: int = Field(default=100, ge=0, le=5000)
    error_backoff_base_sec: float = Field(default=5.0, ge=1.0, le=300.0)
    error_backoff_max_sec: float = Field(default=60.0, ge=5.0, le=3600.0)
    catalog_cache_ttl_sec: int = Field(default=600, ge=30, le=86400)
    heartbeat_interval_sec: int = Field(default=300, ge=30, le=86400)
    pg_prepare_threshold: int = Field(default=1, ge=0, le=100)

    # Logging
    log_dir: Path = Path("logs")
    log_level: str = "INFO"
    log_json: bool = False
    log_max_bytes: int = Field(default=20_971_520, ge=1_048_576, le=524_288_000)
    log_backup_count: int = Field(default=14, ge=1, le=90)

    @field_validator("simrs_schema", "openlab_schema")
    @classmethod
    def _validate_schema(cls, val: str) -> str:
        cleaned = (val or "").strip()
        if not _VALID_SCHEMA_RE.match(cleaned):
            raise ValueError(f"Unsafe PostgreSQL schema identifier: {val!r}")
        return cleaned

    @field_validator("log_level")
    @classmethod
    def _validate_log_level(cls, val: str) -> str:
        upper = (val or "INFO").strip().upper()
        if upper not in {"DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"}:
            raise ValueError(f"Unsupported log level: {val!r}")
        return upper

    @field_validator("simrs_db_url", "openlab_db_url")
    @classmethod
    def _validate_pg_url(cls, val: str) -> str:
        return _normalize_pg_url(val) if (val or "").strip() else ""

    @field_validator("schedule_time")
    @classmethod
    def _validate_schedule_time(cls, val: str) -> str:
        cleaned = (val or "").strip()
        parts = cleaned.split(":")
        if len(parts) != 2 or not (parts[0].isdigit() and parts[1].isdigit()):
            raise ValueError(f"Invalid KDP_SCHEDULE_TIME={val!r}; expected HH:MM (24-hour)")
        hour, minute = int(parts[0]), int(parts[1])
        if not (0 <= hour <= 23 and 0 <= minute <= 59):
            raise ValueError(f"Invalid KDP_SCHEDULE_TIME={val!r}; expected 00:00..23:59")
        return f"{hour:02d}:{minute:02d}"

    def parsed_schedule_time(self) -> tuple[int, int]:
        hour_str, minute_str = self.schedule_time.split(":")
        return int(hour_str), int(minute_str)

    def parsed_required_demo_ids(self) -> tuple[str, ...]:
        parts = [p.strip() for p in self.demographic_req_ids.split(",") if p.strip()]
        return tuple(dict.fromkeys(parts))

    def parsed_excluded_prefixes(self) -> tuple[str, ...]:
        parts = [p.strip() for p in self.excluded_sample_prefixes.split(",") if p.strip()]
        return tuple(dict.fromkeys(parts))

    def resolved_skip_missing_order(self) -> bool:
        if self.skip_missing_order is not None:
            return bool(self.skip_missing_order)
        return bool(self.skip_missing_simrs)

    def uses_simrs_db(self) -> bool:
        return bool(self.simrs_enabled and self.order_source in ("simrs", "worklist_then_simrs"))

    def effective_order_source(self) -> OrderSourceMode:
        if not self.simrs_enabled:
            return "worklist"
        return self.order_source

    def resolved_infinity_connection_string(self) -> str:
        raw = self.infinity_connection_string.strip()
        if raw:
            return raw
        if self.infinity_dsn.strip():
            parts = [
                f"DSN={self.infinity_dsn.strip()}",
                f"DATABASE={self.infinity_database.strip()}",
                f"PORT={int(self.infinity_port)}",
            ]
            if self.infinity_user.strip():
                parts.append(f"UID={self.infinity_user.strip()}")
            if self.infinity_password:
                parts.append(f"PWD={self.infinity_password}")
            return ";".join(parts)
        return ";".join(
            [
                f"DRIVER={{{self.infinity_driver.strip()}}}",
                f"HOST={self.infinity_host.strip()}",
                f"PORT={int(self.infinity_port)}",
                f"DATABASE={self.infinity_database.strip()}",
                f"UID={self.infinity_user.strip()}",
                f"PWD={self.infinity_password}",
            ]
        )

    def resolved_simrs_db_url(self) -> str | URL:
        if self.simrs_db_url.strip():
            return _normalize_pg_url(self.simrs_db_url)
        return URL.create(
            drivername="postgresql+psycopg",
            username=self.simrs_user.strip(),
            password=self.simrs_password,
            host=self.simrs_host.strip(),
            port=int(self.simrs_port),
            database=self.simrs_db.strip(),
        )

    def resolved_openlab_db_url(self) -> str | URL:
        if self.openlab_db_url.strip():
            return _normalize_pg_url(self.openlab_db_url)
        return URL.create(
            drivername="postgresql+psycopg",
            username=self.openlab_user.strip(),
            password=self.openlab_password,
            host=self.openlab_host.strip(),
            port=int(self.openlab_port),
            database=self.openlab_db.strip(),
        )

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        root = base_dir if base_dir is not None else runtime_base_dir()
        return self.log_dir if self.log_dir.is_absolute() else (root / self.log_dir)
