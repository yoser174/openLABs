-- ---------------------------------------------------------------------------
-- Index parsial fallback multi-row dibuat di luar transaksi (CONCURRENTLY)
-- agar cprr_period_fact tidak terkunci tulis di production. Di SQL editor GUI,
-- jalankan statement ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_cprr_fact_multi_periode
  ON lis.cprr_period_fact (periode) WHERE is_multi_row;
