-- ---------------------------------------------------------------------------
-- Index audit dibuat di luar transaksi (CONCURRENTLY) supaya cprr_period_fact
-- tidak terkunci tulis selama pembuatan index. Jika dijalankan lewat SQL editor
-- GUI, eksekusi statement ini terpisah dari blok BEGIN..COMMIT di atas.
-- ---------------------------------------------------------------------------
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_cprr_fact_audit_order
  ON lis.cprr_period_fact (
    periode,
    ((adjustment_type IS NOT NULL)) DESC,
    rerun_count DESC,
    jum DESC,
    ext_sample_id ASC
  )
  WHERE reconcile_status <> 'MATCHED'
     OR rerun_count > 0
     OR adjustment_type IS NOT NULL;
