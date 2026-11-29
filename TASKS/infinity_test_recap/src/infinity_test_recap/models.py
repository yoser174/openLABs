"""Typed recap, native QC/calibration, bottle, and module models."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class RecapRow:
    """One aggregated ``(rOrderTests, instrument_id, work_unit)`` row for a recap period."""

    periode: str
    ext_sample_id: str | None
    r_orders: str
    r_order_tests: str
    r_tests: str
    test_name: str | None
    external_code: str | None
    jum: int
    instrument_id: str = ""
    instrument_name: str | None = None
    work_unit: str = ""
    validated_runs: int = 0
    has_validated: bool | None = None
    rerun_flag_runs: int = 0
    sample_class: str = "PATIENT"
    val_date: str | None = None
    flag_codes: str | None = None
    module_id: str = ""
    dilution_runs: int = 0
    manual_runs: int = 0
    reagent_lot: str | None = None
    is_stat: bool = False
    has_patient: bool = True
    host_id: str = ""
    order_origin: str = ""
    register_user: str = ""
    rack_info: str = ""


@dataclass(frozen=True, slots=True)
class QcCalRow:
    """Aggregated native Cobas Infinity QC or calibration row from ``tqcResults``."""

    periode: str
    instrument_id: str
    module_id: str
    work_unit: str
    r_tests: str
    run_type: str  # 'QC' | 'CALIBRATOR'
    control_name: str
    run_count: int
    manual_runs: int = 0
    alarm_runs: int = 0


@dataclass(frozen=True, slots=True)
class ReagentBottleRow:
    """Aggregated physical reagent cassette/bottle tracking row from ``tqcBottles``."""

    periode: str
    instrument_id: str
    module_id: str
    r_tests: str
    bottles_loaded: int
    bottles_discarded: int
    distinct_lots: int = 0
    lot_numbers: str | None = None


@dataclass(frozen=True, slots=True)
class InstrumentModuleRow:
    """Instrument module catalog row from ``SQLUser.tInstrumentModules``."""

    module_id: str
    instrument_id: str | None
    module_code: str | None
    description: str | None
