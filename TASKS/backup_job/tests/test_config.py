from __future__ import annotations

from pathlib import Path

import pytest
from pydantic import ValidationError

from openlab_backup.config import Settings, _unescape_java_property


def test_unescape_java_property() -> None:
    assert _unescape_java_property(r"C\:\\Users\\rizal") == r"C:\Users\rizal"
    assert _unescape_java_property("D:/backup") == "D:/backup"
    assert _unescape_java_property("  D\\:\\\\Keys  ") == r"D:\Keys"


def test_keystore_dir_parsed_from_build_conf(tmp_path: Path) -> None:
    jasper_home = tmp_path / "jrs"
    conf = jasper_home / "buildomatic" / "build_conf" / "default"
    conf.mkdir(parents=True)
    (conf / "keystore.init.properties").write_text(
        r"ks=D\:\\Backups\\Keys" + "\n" + r"ksp=D\:\\Backups\\Keys" + "\n",
        encoding="utf-8",
    )

    settings = Settings(_env_file=None, jasper_home=jasper_home)

    assert settings.resolved_keystore_dir() == Path(r"D:\Backups\Keys")


def test_keystore_dir_explicit_override(tmp_path: Path) -> None:
    settings = Settings(
        _env_file=None,
        jasper_home=tmp_path / "jrs",
        jasper_keystore_dir=tmp_path / "keys",
    )

    assert settings.resolved_keystore_dir() == tmp_path / "keys"


def test_db_name_validation_rejects_unsafe_value() -> None:
    with pytest.raises(ValidationError):
        Settings(_env_file=None, db_name="openlab;drop")


def test_db_target_summary_hides_password() -> None:
    settings = Settings(_env_file=None, db_password="hunter2", db_port=5433)

    assert settings.db_target_summary() == "127.0.0.1:5433/openlab"
    assert "hunter2" not in settings.db_target_summary()


def test_env_prefix_is_bak(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("BAK_DB_PORT", "6543")
    monkeypatch.setenv("BAK_RETENTION_DAYS", "21")

    settings = Settings(_env_file=None)

    assert settings.db_port == 6543
    assert settings.retention_days == 21