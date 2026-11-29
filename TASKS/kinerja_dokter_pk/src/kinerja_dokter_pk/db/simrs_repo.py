"""Batch PostgreSQL repository for ``bridging_lis`` SIMRS order timestamps."""

from __future__ import annotations

import re
from collections.abc import Sequence
from datetime import datetime

from sqlalchemy import text
from sqlalchemy.engine import Engine

_VALID_SCHEMA_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def _chunked(items: Sequence[str], size: int) -> list[list[str]]:
    step = max(int(size), 1)
    return [list(items[i : i + step]) for i in range(0, len(items), step)]


class SimrsOrderRepo:
    """Batch read-only lookup on ``bridging_lis.ordered_item`` + ``registration_mapping``."""

    def __init__(self, engine: Engine, *, schema: str = "bridging_lis") -> None:
        if not _VALID_SCHEMA_RE.match(schema):
            raise ValueError(f"Unsafe SIMRS schema name: {schema!r}")
        self._engine = engine
        self._schema = schema

    def fetch_order_item_datetimes(
        self,
        reg_nos: Sequence[str],
        *,
        chunk_size: int = 1000,
    ) -> dict[tuple[str, str], datetime | None]:
        """Fetch latest ``order_item_datetime`` keyed by ``(visite_number_reference, order_item_id)``."""
        unique_regs = sorted({str(r).strip() for r in reg_nos if str(r or "").strip()})
        if not unique_regs:
            return {}

        sql = text(
            f"""
            SELECT
                BTRIM(rm.visite_number_reference::text) AS reg_no,
                BTRIM(oi.order_item_id::text)           AS item_id,
                MAX(oi.order_item_datetime)             AS order_item_dt
            FROM {self._schema}.ordered_item oi
            INNER JOIN {self._schema}.registration_mapping rm
                ON rm.order_number = oi.order_number
            WHERE rm.visite_number_reference = ANY(:reg_nos)
            GROUP BY BTRIM(rm.visite_number_reference::text), BTRIM(oi.order_item_id::text)
            """
        )

        result: dict[tuple[str, str], datetime | None] = {}
        with self._engine.connect() as conn:
            for chunk in _chunked(unique_regs, chunk_size):
                rows = conn.execute(sql, {"reg_nos": chunk}).fetchall()
                for row in rows:
                    reg = str(row[0] or "").strip()
                    item_id = str(row[1] or "").strip()
                    if reg and item_id:
                        result[(reg, item_id)] = row[2]
        return result

    def ping(self) -> bool:
        with self._engine.connect() as conn:
            return bool(conn.execute(text("SELECT 1")).scalar())
