"""Shared job result type and helpers."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Literal

JobStatus = Literal["ok", "failed", "skipped"]


@dataclass
class JobResult:
    name: str
    status: JobStatus
    file: Path | None = None
    bytes: int = 0
    sha256: str | None = None
    duration_sec: float = 0.0
    tool: str = ""
    error: str | None = None

    @property
    def ok(self) -> bool:
        return self.status == "ok"


def tail(text: str, limit: int = 1500) -> str:
    cleaned = (text or "").strip()
    return cleaned[-limit:] if len(cleaned) > limit else cleaned


def redact(text: str, secret: str) -> str:
    if secret:
        return text.replace(secret, "***")
    return text