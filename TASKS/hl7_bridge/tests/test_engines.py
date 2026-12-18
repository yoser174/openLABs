"""Engine factory tests: SIMRS sessions must be read-only, OpenLab stays writable."""

from __future__ import annotations

from hl7_bridge.db import engines
from tests.conftest import make_test_settings


def test_simrs_engine_forces_read_only_session(monkeypatch, tmp_path):
    captured: dict[str, object] = {}

    def fake_create_engine(url, **kwargs):
        captured.update(kwargs)
        return object()

    monkeypatch.setattr(engines, "create_engine", fake_create_engine)
    settings = make_test_settings(tmp_path)
    engines.create_simrs_engine(settings)

    options = captured["connect_args"]["options"]  # type: ignore[index]
    assert "default_transaction_read_only=on" in options
    assert f"search_path={settings.simrs_schema},public" in options


def test_openlab_engine_remains_writable(monkeypatch, tmp_path):
    captured: dict[str, object] = {}

    def fake_create_engine(url, **kwargs):
        captured.update(kwargs)
        return object()

    monkeypatch.setattr(engines, "create_engine", fake_create_engine)
    settings = make_test_settings(tmp_path)
    engines.create_openlab_engine(settings)

    options = captured["connect_args"]["options"]  # type: ignore[index]
    assert "default_transaction_read_only" not in options
    assert f"search_path={settings.openlab_schema},public" in options
