-- ---------------------------------------------------------------------------
-- Index parsial dibuat di luar transaksi (CONCURRENTLY) agar worklist_tindakan
-- tidak terkunci tulis di production. Di SQL editor GUI, jalankan statement
-- ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_worklist_tindakan_tgl_null
  ON lis.worklist_tindakan (no_pendaftaran, kd_tindakan)
  WHERE tgl_tindakan IS NULL;
