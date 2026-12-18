"""Atomic file-drop writer for HL7 ORM^O01 outbox messages."""

from __future__ import annotations

import os
import re
import threading
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

_SAFE_NAME_RE = re.compile(r"[^A-Za-z0-9._-]")


@dataclass(frozen=True, slots=True)
class OutboxResult:
    """Result of one outbox write."""

    path: Path
    bytes_written: int


class OutboxWriter:
    """Writes HL7 messages to a folder using atomic temp-file replacement."""

    def __init__(
        self,
        directory: Path,
        *,
        encoding: str = "utf-8",
        filename_template: str = "{order_key}_{control_code}.hl7",
    ) -> None:
        self._dir = Path(directory)
        self._encoding = encoding
        self._template = filename_template

    def build_filename(self, order_key: str, control_code: Literal["NW", "XO"]) -> str:
        """Build a filesystem-safe, deterministic filename for one order message."""
        safe = _SAFE_NAME_RE.sub("_", order_key).strip("._") or "order"
        return self._template.format(order_key=safe, control_code=control_code)

    def write(
        self,
        message: str,
        *,
        order_key: str,
        control_code: Literal["NW", "XO"],
    ) -> OutboxResult:
        """Write ``message`` as bytes (preserving CR endings) and return the final path.

        Raises ``OSError`` on failure after removing the temp file, so worker
        transport-error handling (flush completed prefix, then re-raise) applies.
        """
        self._dir.mkdir(parents=True, exist_ok=True)
        name = self.build_filename(order_key, control_code)
        final_path = self._dir / name
        tmp_path = self._dir / f".{name}.{os.getpid()}.{threading.get_ident()}.tmp"
        data = message.encode(self._encoding)
        try:
            with open(tmp_path, "wb") as fh:
                fh.write(data)
                fh.flush()
                os.fsync(fh.fileno())
            os.replace(tmp_path, final_path)
        except OSError:
            try:
                tmp_path.unlink(missing_ok=True)
            except OSError:
                pass
            raise
        return OutboxResult(path=final_path, bytes_written=len(data))
