"""SQLAlchemy PostgreSQL engine builders with psycopg v3 prepared statements."""

from __future__ import annotations

from sqlalchemy import create_engine
from sqlalchemy.engine import Engine, URL


def create_pg_engine(
    url: str | URL,
    *,
    prepare_threshold: int = 1,
    connect_timeout_sec: int = 10,
) -> Engine:
    """Create a tuned PostgreSQL SQLAlchemy engine using ``psycopg`` v3."""
    return create_engine(
        url,
        pool_pre_ping=True,
        pool_size=2,
        max_overflow=2,
        pool_recycle=1800,
        connect_args={
            "connect_timeout": connect_timeout_sec,
            "prepare_threshold": max(int(prepare_threshold), 0),
        },
    )
