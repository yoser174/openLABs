"""Typed domain and database models for Kinerja Dokter PK sync."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime


@dataclass(frozen=True, slots=True)
class RawDoctorValidationRow:
    """One validated test row pulled cleanly from Cobas Infinity."""

    result_id: int
    order_id: str
    ext_sample_id: str
    ext_test_id: str
    val_date: datetime | None
    val_hour: object | None
    val_user: str
    ts_datetime: datetime | None


@dataclass(frozen=True, slots=True)
class OrderDemoInfo:
    """Order demographic summary for doctor validator (115) & required fields (123/124)."""

    doctor_code: str | None
    present_demo_ids: frozenset[str]


@dataclass(frozen=True, slots=True)
class OrderTimestamps:
    """Resolved order item & registration timestamps."""

    tgl_tindakan: datetime | None
    tgl_daftar: datetime | None


@dataclass(frozen=True, slots=True)
class KinerjaDokterRow:
    """One normalized row ready for atomic upsert into ``lis.tlyn_hsl_lab``."""

    no_pendaftaran: str
    no_pendaftaran_lab: str
    kd_tindakan_periksa: str
    tgl_tindakan: datetime | None
    tgl_hasil: datetime | None
    userid: str
    tgl_daftar: datetime | None
    nm_pelaksana: str
    send_status: int = 1
    send_status_2: int = 1


@dataclass(frozen=True, slots=True)
class SyncState:
    """Persisted checkpoint row in ``lis.kinerja_dokter_pk_state``."""

    stream_name: str
    watermark_ts: datetime
    watermark_id: int
    rows_synced_total: int
    last_batch_rows: int
    last_skipped_simrs: int
    last_error: str | None


@dataclass(frozen=True, slots=True)
class BatchSummary:
    """Telemetry summary returned by one ``run_once()`` cycle."""

    fetched_raw: int
    qualified_rows: int
    simrs_matched: int
    simrs_skipped: int
    upserted_rows: int
    next_watermark_ts: datetime
    next_watermark_id: int
    elapsed_ms: float


@dataclass(frozen=True, slots=True)
class DrainSummary:
    """Aggregate telemetry summary returned by ``drain()`` / ``backfill``."""

    batches: int
    fetched_raw: int
    qualified_rows: int
    simrs_matched: int
    simrs_skipped: int
    upserted_rows: int
    next_watermark_ts: datetime
    next_watermark_id: int
    elapsed_ms: float
