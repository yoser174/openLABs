"""Unit tests for CLI argument parsing & migration resolution."""

from __future__ import annotations

from pathlib import Path

from kinerja_dokter_pk import cli
from kinerja_dokter_pk.config import Settings


def test_cli_subcommands_parse() -> None:
    parser = cli._build_parser()

    c = parser.parse_args(["check", "--connect"])
    assert c.command == "check"
    assert c.connect is True

    i = parser.parse_args(["init-db"])
    assert i.command == "init-db"

    r = parser.parse_args(["run", "--once"])
    assert r.command == "run"
    assert r.once is True
    assert r.drain is False

    rd = parser.parse_args(["run", "--drain"])
    assert rd.command == "run"
    assert rd.drain is True

    bf_default = parser.parse_args(["backfill"])
    assert bf_default.command == "backfill"
    assert bf_default.from_ts == "ytd"
    assert bf_default.to_ts is None
    assert bf_default.resume is False

    bf_range = parser.parse_args(
        ["backfill", "--from", "2026-01-01", "--to", "2026-11-29", "--resume"]
    )
    assert bf_range.from_ts == "2026-01-01"
    assert bf_range.to_ts == "2026-11-29"
    assert bf_range.resume is True

    st = parser.parse_args(["status"])
    assert st.command == "status"

    wm = parser.parse_args(["set-watermark", "--ts", "20261127161447", "--id", "42"])
    assert wm.command == "set-watermark"
    assert wm.ts == "20261127161447"
    assert wm.id == 42


def test_default_migration_path_resolves_0030() -> None:
    path = cli._default_migration_path()
    assert path.name == "0030_kinerja_dokter_pk_sync.sql"
    assert isinstance(path, Path)


def test_make_repos_skips_simrs_when_disabled() -> None:
    settings = Settings(_env_file=None)
    inf_client, _, micro_repo, simrs_engine, simrs_repo, openlab_engine, _ = cli._make_repos(settings)
    try:
        assert simrs_engine is None
        assert simrs_repo is None
        assert micro_repo is None
    finally:
        inf_client.close()
        openlab_engine.dispose()


def test_make_repos_builds_micro_repo_only_when_enabled() -> None:
    settings = Settings(_env_file=None, mk_enabled=True)
    inf_client, _, micro_repo, simrs_engine, _, openlab_engine, _ = cli._make_repos(settings)
    try:
        assert micro_repo is not None
        assert simrs_engine is None
    finally:
        inf_client.close()
        openlab_engine.dispose()
