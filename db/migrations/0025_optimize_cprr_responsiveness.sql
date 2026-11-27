-- 0025_optimize_cprr_responsiveness.sql
-- Mempercepat lis.fn_simrs_monthly_orders_by_kd(p_periode) agar tidak perlu melakukan
-- sequential scan terhadap ratusan ribu baris lis.worklist_header.

CREATE INDEX IF NOT EXISTS idx_wh_tgl_ym
  ON lis.worklist_header (LEFT(tanggal_terima, 7));

CREATE INDEX IF NOT EXISTS idx_wh_tgl_my
  ON lis.worklist_header (SUBSTRING(tanggal_terima FROM 4 FOR 7));

ANALYZE lis.worklist_header;
