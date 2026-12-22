"""Structured logging setup with rotating gzip-compressed files and optional HL7 wire log."""

from __future__ import annotations

import gzip
import logging
import logging.handlers
import os
import shutil
import sys
from pathlib import Path

import structlog

from hl7_bridge.config import Settings

WIRE_LOGGER_NAME = "hl7_bridge.wire"


def _gzip_rotator(source: str, dest: str) -> None:
    """Compress rotated log files to ``.gz`` and remove the uncompressed source."""
    with open(source, "rb") as f_in, gzip.open(dest, "wb") as f_out:
        shutil.copyfileobj(f_in, f_out)
    os.remove(source)


def _gzip_namer(default_name: str) -> str:
    return f"{default_name}.gz"


def _make_rotating_handler(
    path: Path,
    level: int,
    max_bytes: int,
    backup_count: int,
    formatter: logging.Formatter,
) -> logging.handlers.RotatingFileHandler:
    handler = logging.handlers.RotatingFileHandler(
        filename=path,
        maxBytes=max_bytes,
        backupCount=backup_count,
        encoding="utf-8",
    )
    handler.setLevel(level)
    handler.setFormatter(formatter)
    handler.rotator = _gzip_rotator
    handler.namer = _gzip_namer
    return handler


def configure_logging(
    settings: Settings,
    *,
    base_dir: Path | None = None,
) -> logging.Logger | None:
    """Configure root stdlib + structlog pipelines and return optional HL7 wire logger."""
    log_dir = settings.resolved_log_dir(base_dir)
    log_dir.mkdir(parents=True, exist_ok=True)
    numeric_level = getattr(logging, settings.log_level, logging.INFO)

    shared_processors: list[structlog.types.Processor] = [
        structlog.contextvars.merge_contextvars,
        structlog.stdlib.add_logger_name,
        structlog.stdlib.add_log_level,
        structlog.stdlib.PositionalArgumentsFormatter(),
        structlog.processors.TimeStamper(fmt="%Y-%m-%d %H:%M:%S", utc=False),
        structlog.processors.StackInfoRenderer(),
        structlog.processors.UnicodeDecoder(),
    ]

    structlog.configure(
        processors=[
            *shared_processors,
            structlog.stdlib.ProcessorFormatter.wrap_for_formatter,
        ],
        logger_factory=structlog.stdlib.LoggerFactory(),
        wrapper_class=structlog.stdlib.BoundLogger,
        cache_logger_on_first_use=True,
    )

    if settings.log_json:
        file_renderer: structlog.types.Processor = structlog.processors.JSONRenderer()
        console_renderer: structlog.types.Processor = structlog.processors.JSONRenderer()
    else:
        file_renderer = structlog.dev.ConsoleRenderer(colors=False)
        console_renderer = structlog.dev.ConsoleRenderer(
            colors=sys.stdout.isatty(),
        )

    file_formatter = structlog.stdlib.ProcessorFormatter(
        foreign_pre_chain=shared_processors,
        processors=[
            structlog.stdlib.ProcessorFormatter.remove_processors_meta,
            structlog.processors.format_exc_info,
            file_renderer,
        ],
    )
    console_formatter = structlog.stdlib.ProcessorFormatter(
        foreign_pre_chain=shared_processors,
        processors=[
            structlog.stdlib.ProcessorFormatter.remove_processors_meta,
            structlog.processors.format_exc_info,
            console_renderer,
        ],
    )

    root_logger = logging.getLogger()
    root_logger.handlers.clear()
    root_logger.setLevel(numeric_level)

    console_handler = logging.StreamHandler(sys.stdout)
    console_handler.setLevel(numeric_level)
    console_handler.setFormatter(console_formatter)
    root_logger.addHandler(console_handler)

    info_handler = _make_rotating_handler(
        path=log_dir / "bridge.log",
        level=logging.INFO,
        max_bytes=settings.log_max_bytes,
        backup_count=settings.log_backup_count,
        formatter=file_formatter,
    )
    root_logger.addHandler(info_handler)

    error_handler = _make_rotating_handler(
        path=log_dir / "bridge_error.log",
        level=logging.WARNING,
        max_bytes=settings.log_max_bytes,
        backup_count=settings.log_backup_count,
        formatter=file_formatter,
    )
    root_logger.addHandler(error_handler)

    if settings.log_json_file:
        json_formatter = structlog.stdlib.ProcessorFormatter(
            foreign_pre_chain=shared_processors,
            processors=[
                structlog.stdlib.ProcessorFormatter.remove_processors_meta,
                structlog.processors.format_exc_info,
                structlog.processors.JSONRenderer(sort_keys=True),
            ],
        )
        json_handler = _make_rotating_handler(
            path=log_dir / "bridge.jsonl",
            level=logging.INFO,
            max_bytes=settings.log_max_bytes,
            backup_count=settings.log_backup_count,
            formatter=json_formatter,
        )
        root_logger.addHandler(json_handler)

    logging.getLogger("sqlalchemy.engine").setLevel(logging.WARNING)
    logging.getLogger("sqlalchemy.pool").setLevel(logging.WARNING)

    wire_logger = logging.getLogger(WIRE_LOGGER_NAME)
    wire_logger.handlers.clear()
    wire_logger.propagate = False
    if settings.log_hl7_payloads:
        wire_logger.setLevel(logging.DEBUG)
        wire_formatter = logging.Formatter("%(asctime)s | %(message)s", "%Y-%m-%d %H:%M:%S")
        wire_handler = _make_rotating_handler(
            path=log_dir / "hl7_wire.log",
            level=logging.DEBUG,
            max_bytes=settings.log_max_bytes,
            backup_count=settings.log_backup_count,
            formatter=wire_formatter,
        )
        wire_logger.addHandler(wire_handler)
        return wire_logger

    wire_logger.setLevel(logging.CRITICAL + 1)
    return None
