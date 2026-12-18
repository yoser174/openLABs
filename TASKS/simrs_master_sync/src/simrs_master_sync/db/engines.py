"""SQLAlchemy engine factories; SIMRS sessions are forced read-only."""

from __future__ import annotations

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine

from simrs_master_sync.config import Settings


def simrs_session_options(schema: str, statement_timeout_sec: int) -> str:
    """libpq options: read-only transaction, schema search path, query timeout."""
    return (
        f"-csearch_path={schema},public"
        " -cdefault_transaction_read_only=on"
        f" -cstatement_timeout={int(statement_timeout_sec) * 1000}"
    )


def create_simrs_engine(settings: Settings) -> Engine:
    """Create a pooled engine for SIMRS where every session is read-only."""
    return create_engine(
        settings.resolved_simrs_url(),
        pool_size=2,
        max_overflow=1,
        pool_pre_ping=True,
        pool_recycle=1800,
        connect_args={
            "options": simrs_session_options(
                settings.simrs_schema,
                settings.statement_timeout_sec,
            ),
            "prepare_threshold": None,
        },
    )


def create_openlab_engine(settings: Settings) -> Engine:
    """Create a pooled engine for the OpenLab master target (writable)."""
    return create_engine(
        settings.resolved_openlab_url(),
        pool_size=2,
        max_overflow=1,
        pool_pre_ping=True,
        pool_recycle=1800,
        connect_args={
            "options": f"-csearch_path={settings.openlab_schema},public",
            "prepare_threshold": None,
        },
    )
