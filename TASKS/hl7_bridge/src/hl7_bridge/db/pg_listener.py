"""Real-time PostgreSQL LISTEN/NOTIFY listener for instant ``kirim_order`` resend wakeups."""

from __future__ import annotations

import re
import threading

import psycopg
import structlog

from hl7_bridge.config import Settings

_VALID_CHANNEL_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


class PostgresNotifyListener:
    """Listens on a PostgreSQL ``NOTIFY`` channel in a background thread and wakes the worker."""

    def __init__(
        self,
        settings: Settings,
        *,
        stop_event: threading.Event,
        wake_event: threading.Event,
        channel: str = "hl7_kirim_order",
    ) -> None:
        if not _VALID_CHANNEL_RE.match(channel):
            raise ValueError(f"Invalid PostgreSQL channel name: {channel!r}")
        self._settings = settings
        self._stop_event = stop_event
        self._wake_event = wake_event
        self._channel = channel
        self._pending_flag = threading.Event()
        self._pending_flag.set()  # Perform one initial drain at startup.
        self._healthy = threading.Event()
        self._thread: threading.Thread | None = None
        self._log = structlog.get_logger("pg_listener")

    @property
    def is_healthy(self) -> bool:
        """True while the dedicated PostgreSQL LISTEN connection is active."""
        return self._healthy.is_set()

    def trigger_signal(self) -> None:
        """Mark a pending resend notification and wake the worker loop immediately."""
        self._pending_flag.set()
        self._wake_event.set()

    def consume_resend_signal(self) -> bool:
        """Return ``True`` if a notification arrived or listener is unhealthy (poll fallback)."""
        if self._pending_flag.is_set():
            self._pending_flag.clear()
            return True
        if not self._healthy.is_set():
            return True
        return False

    def _open_connection(self) -> psycopg.Connection[tuple[object, ...]]:
        if (
            self._settings.openlab_db_url is not None
            and self._settings.openlab_db_url.get_secret_value().strip()
        ):
            raw_url = self._settings.openlab_db_url.get_secret_value().strip()
            conninfo = raw_url.replace("postgresql+psycopg://", "postgresql://", 1)
            return psycopg.connect(conninfo, autocommit=True)

        return psycopg.connect(
            host=self._settings.openlab_host,
            port=self._settings.openlab_port,
            dbname=self._settings.openlab_db,
            user=self._settings.openlab_user,
            password=self._settings.openlab_password.get_secret_value(),
            autocommit=True,
        )

    def _run_loop(self) -> None:
        while not self._stop_event.is_set():
            conn: psycopg.Connection[tuple[object, ...]] | None = None
            try:
                conn = self._open_connection()
                conn.execute(f"LISTEN {self._channel}")
                self._healthy.set()
                self._pending_flag.set()
                self._wake_event.set()
                self._log.info("PG LISTEN connected", channel=self._channel)

                while not self._stop_event.is_set():
                    for _notify in conn.notifies(timeout=1.0):
                        if self._stop_event.is_set():
                            break
                        self._pending_flag.set()
                        self._wake_event.set()
            except (psycopg.Error, OSError) as exc:
                self._healthy.clear()
                if not self._stop_event.is_set():
                    self._log.warning(
                        "PG LISTEN disconnected; falling back to poll and retrying",
                        channel=self._channel,
                        error=str(exc),
                    )
                    self._stop_event.wait(timeout=5.0)
            finally:
                self._healthy.clear()
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass

    def start(self) -> None:
        """Start the background ``LISTEN`` thread."""
        if self._thread is not None and self._thread.is_alive():
            return
        self._thread = threading.Thread(
            target=self._run_loop,
            name="pg-notify-listener",
            daemon=True,
        )
        self._thread.start()

    def stop(self, timeout: float = 3.0) -> None:
        """Wait for the background ``LISTEN`` thread to exit after ``stop_event`` is set."""
        if self._thread is not None:
            self._thread.join(timeout=timeout)
            self._thread = None
