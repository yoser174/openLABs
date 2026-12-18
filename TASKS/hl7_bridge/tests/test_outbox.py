"""Tests for the atomic ORM^O01 outbox file writer."""

from __future__ import annotations

from pathlib import Path

import pytest

from hl7_bridge.transport.outbox import OutboxWriter


def test_write_creates_file_with_cr_endings(tmp_path: Path):
    writer = OutboxWriter(tmp_path / "outbox")
    message = "MSH|^~\\&|SIMRS|FATMAWATI\rPID|1||000872835\r"
    result = writer.write(message, order_key="26120400450", control_code="NW")

    assert result.path == tmp_path / "outbox" / "26120400450_NW.hl7"
    assert result.bytes_written == len(message.encode("utf-8"))
    data = result.path.read_bytes()
    assert data == message.encode("utf-8")
    assert b"\n" not in data
    assert list((tmp_path / "outbox").glob("*.tmp")) == []


def test_write_is_deterministic_and_overwrites(tmp_path: Path):
    writer = OutboxWriter(tmp_path / "outbox")
    first = writer.write("MSH|first\r", order_key="K1", control_code="NW")
    second = writer.write("MSH|second\r", order_key="K1", control_code="NW")

    assert first.path == second.path
    assert first.path.read_bytes() == b"MSH|second\r"


def test_build_filename_sanitizes_order_key(tmp_path: Path):
    writer = OutboxWriter(tmp_path)
    assert writer.build_filename("12/34|56", "NW") == "12_34_56_NW.hl7"
    assert writer.build_filename("../../etc", "XO") == "etc_XO.hl7"
    assert writer.build_filename("", "NW") == "order_NW.hl7"


def test_write_creates_parent_directories(tmp_path: Path):
    writer = OutboxWriter(tmp_path / "a" / "b" / "outbox")
    result = writer.write("MSH|\r", order_key="K", control_code="NW")
    assert result.path.is_file()


def test_write_propagates_oserror_and_cleans_tmp(tmp_path: Path, monkeypatch):
    writer = OutboxWriter(tmp_path / "outbox")

    def boom(src, dst):
        raise OSError("replace failed")

    monkeypatch.setattr("hl7_bridge.transport.outbox.os.replace", boom)
    with pytest.raises(OSError):
        writer.write("MSH|\r", order_key="K", control_code="NW")

    assert list((tmp_path / "outbox").glob("*.tmp")) == []
