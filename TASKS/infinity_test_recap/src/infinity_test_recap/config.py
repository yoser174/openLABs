"""Configuration (env prefix ``RCP_``) for the Infinity test-recap task."""

from __future__ import annotations

import re
import sys
from pathlib import Path
from typing import Literal

from pydantic import Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import URL

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")
_VALID_INSTRUMENT_RE = re.compile(r"^[a-zA-Z0-9_.|:\-]+$")
ParamMode = Literal["auto", "odbc", "varchar", "inline"]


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
    """Typed settings for the read-only Infinity recap and OpenLab PostgreSQL target."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="RCP_",
        case_sensitive=False,
        extra="ignore",
    )

    # --- Source: Roche Cobas Infinity ODBC (strictly read-only) ---
    infinity_connection_string: SecretStr | None = None
    infinity_dsn: str = "infinity"
    infinity_driver: str = "InterSystems ODBC"
    infinity_host: str = "127.0.0.1"
    infinity_port: int = Field(default=1972, ge=1, le=65535)
    infinity_database: str = "ACB"
    infinity_user: str = "_SYSTEM"
    infinity_password: SecretStr = SecretStr("")
    infinity_connect_timeout_sec: int = Field(default=10, ge=1, le=120)
    # Nightly aggregation is allowed to run longer than the realtime bridge poll.
    infinity_query_timeout_sec: int = Field(default=300, ge=10, le=3600)
    infinity_nolock: bool = True
    infinity_noindex_hints: bool = True
    infinity_param_mode: ParamMode = "auto"

    # --- Target: OpenLab PostgreSQL DB ---
    openlab_db_url: SecretStr | None = None
    openlab_host: str = "127.0.0.1"
    openlab_port: int = Field(default=5433, ge=1, le=65535)
    openlab_db: str = "openlab"
    openlab_user: str = "lis_app"
    openlab_password: SecretStr = SecretStr("")
    openlab_schema: str = "lis"
    pg_prepare_threshold: int = Field(default=1, ge=0)

    # --- Recap scope ---
    # Kosongkan (default) atau isi ALL untuk menarik seluruh instrumen Infinity.
    # Untuk membatasi alat tertentu, pisahkan dengan koma (misal: 572||1,572||2).
    recap_instrument_ids: str = ""
    recap_periods_auto: int = Field(default=2, ge=1, le=24)
    recap_chunk_days: int = Field(default=7, ge=1, le=31)
    recap_export_host_config_id: int = Field(default=14, ge=1)
    recap_count_validated_only: bool = False
    recap_patient_sample_prefixes: str = ""
    recap_qc_sample_patterns: str = "QC,CTRL,CONTROL,CAL,CALIB,CALIBRATOR,BLANK,STD,PME,EQA,DEMO"
    recap_force_locked: bool = False
    recap_sync_qc_cal: bool = True
    recap_sync_bottles: bool = True
    recap_carryover_days: int = Field(default=14, ge=0, le=60)

    # --- Logging ---
    log_dir: Path = Path("logs")
    log_level: str = "INFO"
    log_json: bool = False
    log_max_bytes: int = Field(default=20 * 1024 * 1024, ge=1024)
    log_backup_count: int = Field(default=14, ge=1, le=365)

    @field_validator("openlab_schema")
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

    @field_validator("recap_instrument_ids")
    @classmethod
    def _validate_instruments(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned or cleaned.upper() in ("ALL", "*"):
            return ""
        tokens = [t.strip() for t in cleaned.split(",") if t.strip()]
        if not tokens:
            return ""
        for tok in tokens:
            if not _VALID_INSTRUMENT_RE.match(tok):
                raise ValueError(f"Invalid instrument id {tok!r}")
        return ",".join(tokens)

    def parsed_instrument_ids(self) -> tuple[str, ...]:
        """Return configured Infinity instrument ids, or ``()`` for ALL instruments."""
        if not self.recap_instrument_ids.strip():
            return ()
        return tuple(t.strip() for t in self.recap_instrument_ids.split(",") if t.strip())

    def parsed_patient_sample_prefixes(self) -> tuple[str, ...]:
        """Return optional patient SampleID/ExtSampleID prefixes (empty = allow all)."""
        raw = self.recap_patient_sample_prefixes.strip()
        if not raw:
            return ()
        return tuple(t.strip().upper() for t in raw.split(",") if t.strip())

    def parsed_qc_sample_patterns(self) -> tuple[str, ...]:
        """Return uppercased tokens marking QC/Calibrator/non-patient samples."""
        raw = self.recap_qc_sample_patterns.strip()
        if not raw:
            return ()
        return tuple(t.strip().upper() for t in raw.split(",") if t.strip())

    def resolved_log_dir(self, base_dir: Path | None = None) -> Path:
        if self.log_dir.is_absolute():
            return self.log_dir
        root = base_dir if base_dir is not None else runtime_base_dir()
        return root / self.log_dir

    def resolved_openlab_url(self) -> URL | str:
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
        """Return non-sensitive display summary for logs and ``check`` output."""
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
