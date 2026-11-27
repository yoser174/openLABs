-- Indeks parsial untuk mempercepat Monitoring Kritis (QValid, QHasil, UnitLapor)
-- pada tabel lis.result_detail (hanya mengindeks baris kritis yang belum dilaporkan).

SET search_path TO lis, public;

CREATE INDEX IF NOT EXISTS idx_result_detail_kritis_unreported
  ON lis.result_detail (tgl_validasi DESC NULLS LAST, id DESC)
  WHERE lapor_waktu IS NULL
    AND lapor_user IS NULL
    AND flag IN ('KRITIS HIGH', 'KRITIS LOW', 'KRITIS');

CREATE INDEX IF NOT EXISTS idx_result_detail_kritis_alarm
  ON lis.result_detail (id)
  WHERE lapor_waktu IS NULL
    AND lapor_user IS NULL
    AND status IS NULL
    AND flag IN ('KRITIS HIGH', 'KRITIS LOW', 'KRITIS');
