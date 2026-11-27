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
