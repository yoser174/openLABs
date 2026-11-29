"""Unit tests for CLI parsing, period resolution, and migration path discovery."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

from infinity_test_recap import cli
from infinity_test_recap.config import Settings
from infinity_test_recap.periods import PeriodError


def test_parser_recap_periods_and_backfill() -> None:
    parser = cli._build_parser()

    parsed = parser.parse_args(["recap", "--period", "202611", "--dry-run"])
    assert parsed.command == "recap"
    assert parsed.period == ["202611"]
    assert parsed.dry_run is True

    backfill = parser.parse_args(
        ["recap", "--backfill-from", "202601", "--backfill-to", "202603"]
    )
    assert backfill.backfill_from == "202601"
    assert backfill.backfill_to == "202603"

    explain_default = parser.parse_args(["explain"])
    assert explain_default.command == "explain"
    assert explain_default.period is None

    explain_period = parser.parse_args(["explain", "--period", "202611"])
    assert explain_period.command == "explain"
    assert explain_period.period == "202611"

    inspect_cmd = parser.parse_args(["inspect-indexes"])
    assert inspect_cmd.command == "inspect-indexes"

    schema_default = parser.parse_args(["inspect-schema"])
    assert schema_default.command == "inspect-schema"
    assert schema_default.schema == "SQLUser"
    assert schema_default.tables is None
    assert schema_default.samples == 0
    assert schema_default.no_probe is False
    assert schema_default.list_all is False
    assert schema_default.max_tables == 60

    schema_custom = parser.parse_args(
        [
            "inspect-schema",
            "--tables",
            "tqcResults,tqcControls",
            "--domains",
            "qc,calibration",
            "--samples",
            "3",
            "--no-probe",
            "--list-all",
            "--max-tables",
            "25",
            "--out-dir",
            "out_reports",
        ]
    )
    assert schema_custom.tables == "tqcResults,tqcControls"
    assert schema_custom.domains == "qc,calibration"
    assert schema_custom.samples == 3
    assert schema_custom.no_probe is True
    assert schema_custom.list_all is True
    assert schema_custom.max_tables == 25
    assert schema_custom.out_dir == Path("out_reports")

    unreg_default = parser.parse_args(["inspect-unregistered"])
    assert unreg_default.command == "inspect-unregistered"
    assert unreg_default.schema == "SQLUser"
    assert unreg_default.period is None
    assert unreg_default.days == 30
    assert unreg_default.samples == 30
    assert unreg_default.trace_per_instrument == 15

    unreg_custom = parser.parse_args(
        [
            "inspect-unregistered",
            "--period",
            "202611",
            "--days",
            "14",
            "--samples",
            "50",
            "--trace-per-instrument",
            "20",
            "--out-dir",
            "logs_unreg",
        ]
    )
    assert unreg_custom.period == "202611"
    assert unreg_custom.days == 14
    assert unreg_custom.samples == 50
    assert unreg_custom.trace_per_instrument == 20
    assert unreg_custom.out_dir == Path("logs_unreg")


def test_resolve_periods_explicit_comma_list_dedupes() -> None:
    parser = cli._build_parser()
    args = parser.parse_args(["recap", "--period", "202611,202610,202611"])
    periods = cli._resolve_periods(Settings(_env_file=None), args)
    assert periods == ["202611", "202610"]


def test_resolve_periods_auto_uses_configured_count() -> None:
    parser = cli._build_parser()
    args = parser.parse_args(["recap"])
    periods = cli._resolve_periods(Settings(_env_file=None, recap_periods_auto=3), args)
    assert len(dict.fromkeys(periods)) == 3
    assert all(len(p) == 6 and p.isdigit() for p in periods)


def test_resolve_periods_backfill_requires_both_bounds() -> None:
    parser = cli._build_parser()
    args = parser.parse_args(["recap", "--backfill-from", "202601"])
    with pytest.raises(PeriodError):
        cli._resolve_periods(Settings(_env_file=None), args)


def test_default_migration_path_shallow_layout(tmp_path: Path, monkeypatch) -> None:
    cwd_dir = tmp_path / "cwd"
    (cwd_dir / "migrations").mkdir(parents=True)
    env_sql = cwd_dir / "migrations" / cli.MIGRATION_FILENAME
    env_sql.write_text("-- test", encoding="utf-8")

    monkeypatch.chdir(cwd_dir)
    assert cli._default_migration_path() == env_sql


def test_default_migration_path_frozen_exe_dir(tmp_path: Path, monkeypatch) -> None:
    cwd_dir = tmp_path / "empty_cwd"
    exe_dir = tmp_path / "exe"
    cwd_dir.mkdir()
    (exe_dir / "migrations").mkdir(parents=True)
    exe_sql = exe_dir / "migrations" / cli.MIGRATION_FILENAME
    exe_sql.write_text("-- exe", encoding="utf-8")

    monkeypatch.chdir(cwd_dir)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(exe_dir / "infinity-test-recap.exe"))
    monkeypatch.setattr(cli, "__file__", str(tmp_path / "cli.py"))

    assert cli._default_migration_path() == exe_sql
