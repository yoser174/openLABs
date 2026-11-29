from __future__ import annotations

import os
from pathlib import Path

from openlab_backup.config import Settings
from openlab_backup.jobs.jasper_export import (
    build_export_command,
    run_jasper_export,
    stage_keystore,
)


def _settings(tmp_path: Path, **overrides) -> Settings:
    values = {"_env_file": None, "output_dir": tmp_path}
    values.update(overrides)
    return Settings(**values)


def test_build_export_command() -> None:
    java = Path("java.exe")
    dest = Path("out") / "jasperserver.zip"

    command = build_export_command(java, dest)

    assert command[0] == str(java)
    classpath = command[command.index("-cp") + 1]
    assert "conf_source/ieCe" in classpath.split(os.pathsep)
    assert "build_conf/default" in classpath.split(os.pathsep)
    assert "com.jaspersoft.jasperserver.export.ExportCommand" in command
    assert command[command.index("com.jaspersoft.jasperserver.export.ExportCommand") + 1] == "export"
    assert command[command.index("--output-zip") + 1] == str(dest)
    assert "--everything" in command


def test_stage_keystore_copies_files(tmp_path: Path, log) -> None:
    keys = tmp_path / "keys"
    keys.mkdir()
    (keys / ".jrsks").write_text("ks", encoding="utf-8")
    (keys / ".jrsksp").write_text("ksp", encoding="utf-8")
    staging = tmp_path / "staging"
    staging.mkdir()
    settings = _settings(tmp_path, jasper_keystore_dir=keys)

    copied = stage_keystore(settings, staging, log)

    assert copied == ["jasper-keystore/.jrsks", "jasper-keystore/.jrsksp"]
    assert (staging / "jasper-keystore" / ".jrsks").read_text(encoding="utf-8") == "ks"


def test_stage_keystore_missing_returns_empty(tmp_path: Path, log) -> None:
    staging = tmp_path / "staging"
    staging.mkdir()
    settings = _settings(tmp_path, jasper_keystore_dir=tmp_path / "missing")

    assert stage_keystore(settings, staging, log) == []


def test_stage_keystore_disabled(tmp_path: Path, log) -> None:
    keys = tmp_path / "keys"
    keys.mkdir()
    (keys / ".jrsks").write_text("ks", encoding="utf-8")
    staging = tmp_path / "staging"
    staging.mkdir()
    settings = _settings(
        tmp_path,
        jasper_keystore_dir=keys,
        jasper_include_keystore=False,
    )

    assert stage_keystore(settings, staging, log) == []


def test_run_jasper_export_fails_fast_without_buildomatic(tmp_path: Path, log) -> None:
    settings = _settings(tmp_path, jasper_home=tmp_path / "missing", java_path=Path("java.exe"))

    result = run_jasper_export(settings, tmp_path / "jasperserver.zip", log)

    assert not result.ok
    assert "buildomatic" in (result.error or "")