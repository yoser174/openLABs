"""Unit tests for frozen/portable path resolution and runtime check command."""

from __future__ import annotations

import sys
from pathlib import Path

from hl7_bridge import cli
from hl7_bridge.config import Settings, resolve_env_file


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
    monkeypatch.setattr(sys, "executable", str(exe_dir / "hl7-bridge.exe"))

    # Explicit always wins.
    assert resolve_env_file(explicit_env) == explicit_env

    # When neither CWD nor exe_dir has .env, falls back to exe_dir / ".env".
    assert resolve_env_file() == exe_env

    # When only exe_dir has .env, use exe_dir / ".env".
    exe_env.write_text("HL7_OPENLAB_HOST=10.0.0.1\n", encoding="utf-8")
    assert resolve_env_file() == exe_env

    # When CWD also has .env, CWD takes precedence.
    cwd_env.write_text("HL7_OPENLAB_HOST=10.0.0.2\n", encoding="utf-8")
    assert resolve_env_file() == cwd_env


def test_settings_resolved_log_dir(tmp_path: Path, monkeypatch) -> None:
    exe_dir = tmp_path / "portable_bin"
    exe_dir.mkdir()
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(exe_dir / "hl7-bridge.exe"))

    rel_settings = Settings(_env_file=None, log_dir=Path("logs"))
    assert rel_settings.resolved_log_dir() == exe_dir / "logs"

    custom_base = tmp_path / "custom_base"
    assert rel_settings.resolved_log_dir(custom_base) == custom_base / "logs"

    abs_dir = (tmp_path / "abs_logs").resolve()
    abs_settings = Settings(_env_file=None, log_dir=abs_dir)
    assert abs_settings.resolved_log_dir(custom_base) == abs_dir


def test_default_migration_path_frozen_and_shallow(tmp_path: Path, monkeypatch) -> None:
    cwd_dir = tmp_path / "empty_cwd"
    exe_dir = tmp_path / "exe"
    meipass_dir = tmp_path / "_mei"
    cwd_dir.mkdir()
    (exe_dir / "migrations").mkdir(parents=True)
    (meipass_dir / "migrations").mkdir(parents=True)

    meipass_sql = meipass_dir / "migrations" / "0012_hl7_bridge.sql"
    meipass_sql.write_text("-- meipass", encoding="utf-8")

    monkeypatch.chdir(cwd_dir)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(exe_dir / "hl7-bridge.exe"))
    monkeypatch.setattr(sys, "_MEIPASS", str(meipass_dir), raising=False)
    # Shallow path (only 2 parents) must not raise IndexError.
    monkeypatch.setattr(cli, "__file__", str(tmp_path / "cli.py"))

    assert cli._default_migration_path() == meipass_sql

    # External migration file next to executable overrides bundled copy.
    exe_sql = exe_dir / "migrations" / "0012_hl7_bridge.sql"
    exe_sql.write_text("-- external", encoding="utf-8")
    assert cli._default_migration_path() == exe_sql


def test_cli_check_command(capsys, tmp_path: Path, monkeypatch) -> None:
    monkeypatch.chdir(tmp_path)
    migration_dir = tmp_path / "migrations"
    migration_dir.mkdir()
    (migration_dir / "0012_hl7_bridge.sql").write_text("-- test", encoding="utf-8")

    rc = cli.main(["check"])
    captured = capsys.readouterr()

    assert rc == 0
    assert "psycopg_impl   : binary (OK)" in captured.out
    assert "dialect.postgresql+psycopg: OK" in captured.out
    assert "simrs_target   :" in captured.out
    assert "infinity_target:" in captured.out
    assert "0012_hl7_bridge.sql (exists)" in captured.out
    assert "pymysql" not in captured.out
    assert "pyodbc" not in captured.out


def test_cli_infinity_env_and_flags(capsys, tmp_path: Path, monkeypatch) -> None:
    monkeypatch.chdir(tmp_path)
    migration_dir = tmp_path / "migrations"
    migration_dir.mkdir()
    (migration_dir / "0012_hl7_bridge.sql").write_text("-- test", encoding="utf-8")
    (tmp_path / ".env").write_text("HL7_INFINITY_ENABLED=false\n", encoding="utf-8")

    rc = cli.main(["check"])
    captured = capsys.readouterr()

    assert rc == 0
    assert "enabled=DISABLED" in captured.out

    parser = cli._build_parser()
    assert parser.parse_args(["run", "--no-infinity"]).infinity is False
    assert parser.parse_args(["run", "--infinity"]).infinity is True
    assert parser.parse_args(["run"]).infinity is None
    assert parser.parse_args(["send-one", "REG1", "--no-infinity"]).infinity is False
