"""Retention policy for backup bundles."""

from __future__ import annotations

import re
from datetime import datetime, timedelta
from pathlib import Path

BUNDLE_RE = re.compile(r"^openlab_backup_(\d{8})_(\d{6})(_PARTIAL)?\.zip$")


def parse_bundle_time(path: Path) -> datetime | None:
    match = BUNDLE_RE.match(path.name)
    if match is None:
        return None
    try:
        return datetime.strptime(f"{match.group(1)}_{match.group(2)}", "%Y%m%d_%H%M%S")
    except ValueError:
        return None


def list_bundles(output_dir: Path) -> list[Path]:
    if not output_dir.is_dir():
        return []
    return sorted(p for p in output_dir.iterdir() if p.is_file() and BUNDLE_RE.match(p.name))


def select_expired(
    bundles: list[Path],
    *,
    now: datetime,
    retention_days: int,
    keep_min: int = 1,
) -> list[Path]:
    """Return bundles older than retention_days, always keeping the newest keep_min."""
    existing = [p for p in bundles if p.is_file()]

    def sort_key(path: Path) -> tuple[datetime, float]:
        stamp = parse_bundle_time(path)
        if stamp is None:
            stamp = datetime.fromtimestamp(path.stat().st_mtime)
        return (stamp, path.stat().st_mtime)

    ordered = sorted(existing, key=sort_key, reverse=True)
    protected = set(ordered[: max(keep_min, 1)])
    cutoff = now - timedelta(days=retention_days)

    expired: list[Path] = []
    for path in ordered:
        if path in protected:
            continue
        stamp = parse_bundle_time(path) or datetime.fromtimestamp(path.stat().st_mtime)
        if stamp < cutoff:
            expired.append(path)
    return expired


def cleanup(
    output_dir: Path,
    *,
    now: datetime,
    retention_days: int,
    keep_min: int = 1,
) -> list[Path]:
    """Delete expired bundles and their .sha256 sidecars; return deleted bundle paths."""
    deleted: list[Path] = []
    for bundle in select_expired(
        list_bundles(output_dir),
        now=now,
        retention_days=retention_days,
        keep_min=keep_min,
    ):
        sidecar = bundle.with_name(f"{bundle.name}.sha256")
        bundle.unlink(missing_ok=True)
        sidecar.unlink(missing_ok=True)
        deleted.append(bundle)
    return deleted