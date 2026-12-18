"""SQLAlchemy pooled engine factories for SIMRS and OpenLab PostgreSQL databases."""

from __future__ import annotations

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine

from hl7_bridge.config import Settings


def simrs_session_options(schema: str) -> str:
    """libpq options forcing every SIMRS session into a read-only transaction."""
    return f"-csearch_path={schema},public -cdefault_transaction_read_only=on"


def create_simrs_engine(settings: Settings) -> Engine:
    """Create a pooled SQLAlchemy engine for the SIMRS bridging PostgreSQL database."""
    prepare_threshold = (
        settings.pg_prepare_threshold if settings.pg_prepare_threshold > 0 else None
    )
    return create_engine(
        settings.resolved_simrs_url(),
        pool_size=3,
        max_overflow=2,
        pool_pre_ping=True,
        pool_recycle=1800,
        connect_args={
            "options": simrs_session_options(settings.simrs_schema),
            "prepare_threshold": prepare_threshold,
        },
    )


def create_openlab_engine(settings: Settings) -> Engine:
    """Create a pooled SQLAlchemy engine for the OpenLab PostgreSQL database."""
    prepare_threshold = (
        settings.pg_prepare_threshold if settings.pg_prepare_threshold > 0 else None
    )
    return create_engine(
        settings.resolved_openlab_url(),
        pool_size=3,
        max_overflow=2,
        pool_pre_ping=True,
        pool_recycle=1800,
        connect_args={
            "options": f"-csearch_path={settings.openlab_schema},public",
            "prepare_threshold": prepare_threshold,
        },
    )
