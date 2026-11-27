"""Unit tests for configuration, frozen path resolution, and CLI commands."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

from infinity_results import cli
from infinity_results.config import Settings, resolve_env_file


def test_resolve_env_file_priority(tmp_path: Path, monkeypatch) -> None:
    cwd_dir = tmp_path / "cwd"
    exe_dir = tmp_path / "exe"
    cwd_dir.mkdir()
    exe_dir.mkdir()

    explicit_env = tmp_path / "custom.env"
    cwd_env = cwd_dir / ".env"
    exe_env = exe_dir / ".env"

    monkeypatch.chdir(cwd_dir)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(exe_dir / "infinity-results.exe"))

    assert resolve_env_file(explicit_env) == explicit_env
    assert resolve_env_file() == exe_env

    exe_env.write_text("INF_OPENLAB_HOST=10.0.0.1\n", encoding="utf-8")
    assert resolve_env_file() == exe_env

    cwd_env.write_text("INF_OPENLAB_HOST=10.0.0.2\n", encoding="utf-8")
    assert resolve_env_file() == cwd_env


def test_settings_connection_strings_and_validation() -> None:
    s_dsn = Settings(
        _env_file=None,
        infinity_dsn="infinity",
        infinity_database="ACB",
        infinity_port=1972,
        infinity_user="_SYSTEM",
        infinity_password="pw",
    )
    assert s_dsn.resolved_infinity_connection_string() == (
        "DSN=infinity;DATABASE=ACB;PORT=1972;UID=_SYSTEM;PWD=pw"
    )

    s_dsnless = Settings(
        _env_file=None,
        infinity_dsn="",
        infinity_driver="InterSystems ODBC",
        infinity_host="192.168.1.5",
        infinity_port=1972,
        infinity_database="ACB",
        infinity_user="_SYSTEM",
        infinity_password="pw",
    )
    assert s_dsnless.resolved_infinity_connection_string() == (
        "DRIVER={InterSystems ODBC};SERVER=192.168.1.5;PORT=1972;DATABASE=ACB;UID=_SYSTEM;PWD=pw"
    )

    with pytest.raises(ValueError):
        Settings(_env_file=None, sample_id_prefixes="31; DROP TABLE tOrders")


def test_default_migration_path_frozen_and_shallow(tmp_path: Path, monkeypatch) -> None:
    cwd_dir = tmp_path / "empty_cwd"
    exe_dir = tmp_path / "exe"
    meipass_dir = tmp_path / "_mei"
    cwd_dir.mkdir()
    (exe_dir / "migrations").mkdir(parents=True)
    (meipass_dir / "migrations").mkdir(parents=True)

    meipass_sql = meipass_dir / "migrations" / "0014_infinity_results.sql"
    meipass_sql.write_text("-- meipass", encoding="utf-8")

    monkeypatch.chdir(cwd_dir)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(exe_dir / "infinity-results.exe"))
    monkeypatch.setattr(sys, "_MEIPASS", str(meipass_dir), raising=False)
    monkeypatch.setattr(cli, "__file__", str(tmp_path / "cli.py"))

    assert cli._default_migration_path() == meipass_sql

    exe_sql = exe_dir / "migrations" / "0014_infinity_results.sql"
    exe_sql.write_text("-- external", encoding="utf-8")
    assert cli._default_migration_path() == exe_sql


def test_cli_check_command(capsys, tmp_path: Path, monkeypatch) -> None:
    monkeypatch.chdir(tmp_path)
    migration_dir = tmp_path / "migrations"
    migration_dir.mkdir()
    (migration_dir / "0014_infinity_results.sql").write_text("-- test", encoding="utf-8")

    rc = cli.main(["check"])
    captured = capsys.readouterr()

    assert rc == 0
    assert "psycopg_impl   : binary (OK)" in captured.out
    assert "dialect.postgresql+psycopg: OK" in captured.out
    assert "pyodbc_version :" in captured.out
    assert "read-only" in captured.out
    assert "index_bound    : RegisterDate >= wm - 7d (cap +7d), noindex_hints=True, ts_format=auto" in captured.out
    assert "0014_infinity_results.sql (exists)" in captured.out

    s_custom = Settings(_env_file=None, infinity_ts_format="compact", index_window_days=14)
    assert s_custom.infinity_ts_format == "compact"
    assert s_custom.index_window_days == 14
    with pytest.raises(ValueError):
        Settings(_env_file=None, infinity_ts_format="invalid")  # type: ignore[arg-type]

    parser = cli._build_parser()
    parsed_explain = parser.parse_args(["explain", "--watermark", "2026-11-25T00:00:00"])
    assert parsed_explain.command == "explain"
    assert parsed_explain.watermark_ts == "2026-11-25T00:00:00"
