"""Daemon lifecycle runner with graceful shutdown, backoff, and gentle backlog pacing."""

from __future__ import annotations

import signal
import threading
import time

import structlog

from infinity_results.config import Settings
from infinity_results.db.engines import create_openlab_engine
from infinity_results.db.infinity_client import InfinityReadOnlyClient
from infinity_results.db.infinity_repo import InfinityRepo
from infinity_results.db.openlab_repo import OpenLabResultRepo
from infinity_results.workers.result_worker import ResultSyncWorker


class DaemonRunner:
    """Continuously polls Cobas Infinity (read-only) and syncs batches to OpenLab PostgreSQL."""

    def __init__(self, settings: Settings) -> None:
        self._settings = settings
        self._stop_event = threading.Event()
        self._log = structlog.get_logger("runner")

    def request_stop(self) -> None:
        """Signal the daemon loop to exit cleanly."""
        self._stop_event.set()

    def _install_signal_handlers(self) -> None:
        def _handle_signal(signum: int, _frame: object) -> None:
            self._log.info("Shutdown signal received", signal=signum)
            self.request_stop()

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                signal.signal(sig, _handle_signal)
            except (ValueError, OSError):
                pass

    def _compute_error_backoff(self, consecutive_errors: int) -> float:
        base = self._settings.error_backoff_base_sec
        max_wait = self._settings.error_backoff_max_sec
        exponent = max(0, min(consecutive_errors - 1, 10))
        return float(min(max_wait, base * (2**exponent)))

    def run(self, *, once: bool = False) -> None:
        """Start worker loop and block until completion or shutdown signal."""
        self._install_signal_handlers()

        openlab_engine = create_openlab_engine(self._settings)
        openlab_repo = OpenLabResultRepo(
            openlab_engine,
            schema=self._settings.openlab_schema,
        )
        infinity_client = InfinityReadOnlyClient(
            self._settings.resolved_infinity_connection_string(),
            connect_timeout_sec=self._settings.infinity_connect_timeout_sec,
            query_timeout_sec=self._settings.infinity_query_timeout_sec,
            param_mode=self._settings.infinity_param_mode,
        )
        infinity_repo = InfinityRepo(infinity_client, self._settings)
        worker = ResultSyncWorker(self._settings, infinity_repo, openlab_repo)

        self._log.info(
            "Starting Infinity Results bridge (READ-ONLY)",
            once=once,
            cursor_mode=self._settings.cursor_mode,
            stream_name=self._settings.stream_name,
            infinity_target=self._settings.infinity_target_summary(),
            openlab_host=self._settings.openlab_host,
            openlab_port=self._settings.openlab_port,
            openlab_db=self._settings.openlab_db,
            openlab_schema=self._settings.openlab_schema,
            batch_size=self._settings.batch_size,
            poll_interval_sec=self._settings.poll_interval_sec,
        )

        started_at = time.monotonic()
        last_heartbeat = started_at
        consecutive_errors = 0
        totals = {
            "fetched": 0,
            "transformed": 0,
            "inserted": 0,
            "updated": 0,
            "skipped_catalog": 0,
            "skipped_demographic": 0,
            "errors": 0,
        }

        try:
            while not self._stop_event.is_set():
                cycle_failed = False
                has_more = False
                try:
                    stats = worker.run_once()
                    consecutive_errors = 0
                    has_more = stats.has_more
                    totals["fetched"] += stats.fetched
                    totals["transformed"] += stats.transformed
                    totals["inserted"] += stats.inserted
                    totals["updated"] += stats.updated
                    totals["skipped_catalog"] += stats.skipped_catalog
                    totals["skipped_demographic"] += stats.skipped_demographic
                except Exception as exc:
                    cycle_failed = True
                    consecutive_errors += 1
                    totals["errors"] += 1
                    infinity_client.close()
                    worker.invalidate_state_cache()
                    self._log.error(
                        "Sync cycle failed",
                        error=str(exc),
                        consecutive_errors=consecutive_errors,
                    )
                    try:
                        openlab_repo.record_error(self._settings.stream_name, str(exc))
                    except Exception:
                        pass

                if once:
                    break

                now = time.monotonic()
                if (now - last_heartbeat) >= self._settings.heartbeat_interval_sec:
                    state = worker.current_state
                    self._log.info(
                        "Heartbeat OK",
                        uptime_sec=int(now - started_at),
                        infinity_connected=infinity_client.is_connected,
                        watermark_ts=(
                            state.watermark_ts.isoformat(sep=" ") if state else None
                        ),
                        watermark_id=state.watermark_id if state else None,
                        **totals,
                    )
                    last_heartbeat = now

                if cycle_failed:
                    wait_sec = self._compute_error_backoff(consecutive_errors)
                elif has_more:
                    wait_sec = self._settings.backlog_pause_ms / 1000.0
                else:
                    wait_sec = self._settings.poll_interval_sec

                if wait_sec > 0 and self._stop_event.wait(timeout=wait_sec):
                    break
        finally:
            infinity_client.close()
            openlab_engine.dispose()
            self._log.info("Infinity Results bridge stopped", **totals)
