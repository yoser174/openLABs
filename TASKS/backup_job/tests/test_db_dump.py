from __future__ import annotations

import subprocess
from pathlib import Path
from types import SimpleNamespace

import pytest

from openlab_backup.config import Settings
from openlab_backup.jobs import db_dump
from openlab_backup.jobs.db_dump import build_dump_command, run_db_dump
from openlab_backup.manifest import sha256_file


def _settings(tmp_path: Path, **overrides) -> Settings:
    values = {
        "_env_file": None,
        "db_password": "sekret",
        "db_timeout_sec": 60,
        "output_dir": tmp_path,
    }
    values.update(overrides)
    return Settings(**values)


def test_build_dump_command_flags(tmp_path: Path) -> None:
    settings = _settings(tmp_path, db_port=5433, db_user="postgres", db_compression_level=5)
    pg_dump = tmp_path / "pg_dump.exe"
    dest = tmp_path / "openlab.dump"

    command = build_dump_command(settings, pg_dump, dest)

    assert command[:1] == [str(pg_dump)]
    assert "-w" in command
    assert "-Fc" in command
    assert command[command.index("-Z") + 1] == "5"
    assert command[command.index("-p") + 1] == "5433"
    assert command[command.index("-d") + 1] == "openlab"
    assert command[-2:] == ["-f", str(dest)]


def test_run_db_dump_success_writes_file(tmp_path: Path, monkeypatch, log) -> None:
    settings = _settings(tmp_path)
    pg_dump = tmp_path / "pg_dump.exe"
    pg_dump.write_bytes(b"")
    captured: dict[str, object] = {}

    def fake_run(command, **kwargs):
        if "--version" in command:
            return SimpleNamespace(returncode=0, stdout="pg_dump (PostgreSQL) 18.7", stderr="")
        captured["env"] = kwargs.get("env", {})
        dest = Path(command[command.index("-f") + 1])
        dest.write_bytes(b"pg-dump-payload")
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    monkeypatch.setattr(db_dump.subprocess, "run", fake_run)
    dest = tmp_path / "out" / "openlab.dump"

    result = run_db_dump(settings, dest, log)

    assert result.ok
    assert result.bytes == len(b"pg-dump-payload")
    assert result.sha256 == sha256_file(dest)
    assert "PostgreSQL" in result.tool
    assert captured["env"]["PGPASSWORD"] == "sekret"


def test_run_db_dump_failure_removes_partial(tmp_path: Path, monkeypatch, log) -> None:
    settings = _settings(tmp_path, db_password="sekret")
    pg_dump = tmp_path / "pg_dump.exe"
    pg_dump.write_bytes(b"")

    def fake_run(command, **kwargs):
        if "--version" in command:
            return SimpleNamespace(returncode=0, stdout="pg_dump 18", stderr="")
        dest = Path(command[command.index("-f") + 1])
        dest.write_bytes(b"partial")
        return SimpleNamespace(
            returncode=1,
            stdout="",
            stderr="password sekret rejected",
        )

    monkeypatch.setattr(db_dump.subprocess, "run", fake_run)
    dest = tmp_path / "openlab.dump"

    result = run_db_dump(settings, dest, log)

    assert not result.ok
    assert not dest.exists()
    assert "sekret" not in (result.error or "")
    assert "***" in (result.error or "")


def test_run_db_dump_timeout(tmp_path: Path, monkeypatch, log) -> None:
    settings = _settings(tmp_path)
    pg_dump = tmp_path / "pg_dump.exe"
    pg_dump.write_bytes(b"")

    def fake_run(command, **kwargs):
        if "--version" in command:
            return SimpleNamespace(returncode=0, stdout="pg_dump 18", stderr="")
        raise subprocess.TimeoutExpired(cmd=command, timeout=60)

    monkeypatch.setattr(db_dump.subprocess, "run", fake_run)

    result = run_db_dump(settings, tmp_path / "openlab.dump", log)

    assert not result.ok
    assert "timeout" in (result.error or "").lower()


def test_run_db_dump_skipped_when_disabled(tmp_path: Path, log) -> None:
    settings = _settings(tmp_path, db_enabled=False)

    result = run_db_dump(settings, tmp_path / "openlab.dump", log)

    assert result.status == "skipped"