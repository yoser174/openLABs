from __future__ import annotations

import structlog
import pytest


@pytest.fixture
def log():
    return structlog.get_logger("test")