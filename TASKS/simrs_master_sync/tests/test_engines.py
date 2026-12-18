"""SIMRS engine must force a read-only session; OpenLab stays writable."""

from __future__ import annotations

from simrs_master_sync.db import engines
from tests.conftest import make_settings


def _capture(monkeypatch, factory, settings):
    captured: dict[str, object] = {}

    def fake_create_engine(url, **kwargs):
        captured.update(kwargs)
        return object()

    monkeypatch.setattr(engines, "create_engine", fake_create_engine)
    factory(settings)
    return captured


def test_simrs_engine_is_read_only_with_timeout(monkeypatch, tmp_path):
    settings = make_settings(tmp_path)
    captured = _capture(monkeypatch, engines.create_simrs_engine, settings)

    options = captured["connect_args"]["options"]  # type: ignore[index]
    assert "default_transaction_read_only=on" in options
    assert f"search_path={settings.simrs_schema},public" in options
    assert f"statement_timeout={settings.statement_timeout_sec * 1000}" in options


def test_openlab_engine_remains_writable(monkeypatch, tmp_path):
    settings = make_settings(tmp_path)
    captured = _capture(monkeypatch, engines.create_openlab_engine, settings)

    options = captured["connect_args"]["options"]  # type: ignore[index]
    assert "default_transaction_read_only" not in options
    assert f"search_path={settings.openlab_schema},public" in options
