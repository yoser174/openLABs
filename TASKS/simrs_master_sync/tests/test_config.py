"""Config window semantics."""

from __future__ import annotations

from datetime import datetime, timedelta

from tests.conftest import make_settings


def test_recap_since_zero_means_all_history(tmp_path):
    settings = make_settings(tmp_path).model_copy(update={"recap_days": 0})
    assert settings.recap_since() is None


def test_recap_since_uses_day_window(tmp_path):
    settings = make_settings(tmp_path).model_copy(update={"recap_days": 30})
    since = settings.recap_since()
    assert since is not None
    delta = datetime.now() - since
    assert timedelta(days=29, hours=23) < delta < timedelta(days=30, hours=1)
