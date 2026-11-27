"""SQLAlchemy pooled engine factory for OpenLab PostgreSQL database."""

from __future__ import annotations

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine

from infinity_results.config import Settings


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
