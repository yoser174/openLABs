-- ============================================================================
-- AUDIT READ-ONLY SCHEMA SIMRS (bridging_lis) — hl7_bridge
-- ----------------------------------------------------------------------------
-- Tujuan : inventaris tabel/kolom/index/statistik yang dipakai bridge, plus
--          rencana eksekusi (EXPLAIN) query panas, untuk tuning index.
-- Aman   : seluruh script berjalan dalam transaksi READ ONLY; perintah tulis
--          (INSERT/UPDATE/DELETE/DDL) akan ditolak PostgreSQL.
-- Jalankan: pgAdmin Query Tool (paste seluruh file) atau
--           psql -U user_lis -d bridging_lis -f simrs_readonly_schema_audit.sql
--           Gunakan user yang sama dengan HL7_SIMRS_USER produksi.
-- ============================================================================

BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '120s';

-- ----------------------------------------------------------------------------
-- 1. Tabel di schema bridging_lis + estimasi baris + ukuran
-- ----------------------------------------------------------------------------
SELECT
    c.relname                              AS tabel,
    c.reltuples::bigint                    AS estimasi_baris,
    pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size,
    pg_size_pretty(pg_relation_size(c.oid))       AS table_size,
    pg_size_pretty(pg_indexes_size(c.oid))        AS index_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'bridging_lis'
  AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC;

-- ----------------------------------------------------------------------------
-- 2. Kolom tabel inti (detail data yang tersedia)
-- ----------------------------------------------------------------------------
SELECT
    table_name,
    ordinal_position,
    column_name,
    data_type,
    character_maximum_length,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'bridging_lis'
  AND table_name IN (
      'registration',
      'registration_mapping',
      'ordered_item',
      'demographics'
  )
ORDER BY table_name, ordinal_position;

-- ----------------------------------------------------------------------------
-- 3. Index yang sudah ada
-- ----------------------------------------------------------------------------
SELECT
    tablename,
    indexname,
    indexdef
FROM pg_indexes
WHERE schemaname = 'bridging_lis'
  AND tablename IN (
      'registration',
      'registration_mapping',
      'ordered_item',
      'demographics'
  )
ORDER BY tablename, indexname;

-- ----------------------------------------------------------------------------
-- 4. Primary key / unique / foreign key
-- ----------------------------------------------------------------------------
SELECT
    conrelid::regclass::text AS tabel,
    conname,
    CASE contype
        WHEN 'p' THEN 'PRIMARY KEY'
        WHEN 'u' THEN 'UNIQUE'
        WHEN 'f' THEN 'FOREIGN KEY'
        WHEN 'c' THEN 'CHECK'
        ELSE contype::text
    END AS jenis,
    pg_get_constraintdef(oid) AS definisi
FROM pg_constraint
WHERE connamespace = 'bridging_lis'::regnamespace
  AND conrelid::regclass::text IN (
      'bridging_lis.registration',
      'bridging_lis.registration_mapping',
      'bridging_lis.ordered_item',
      'bridging_lis.demographics'
  )
ORDER BY 1, 2;

-- ----------------------------------------------------------------------------
-- 5. Cek hak akses user saat ini (harusnya SELECT saja, tanpa tulis)
-- ----------------------------------------------------------------------------
SELECT
    t.tablename,
    has_table_privilege(current_user, format('bridging_lis.%I', t.tablename), 'SELECT')   AS can_select,
    has_table_privilege(current_user, format('bridging_lis.%I', t.tablename), 'INSERT')   AS can_insert,
    has_table_privilege(current_user, format('bridging_lis.%I', t.tablename), 'UPDATE')   AS can_update,
    has_table_privilege(current_user, format('bridging_lis.%I', t.tablename), 'DELETE')   AS can_delete,
    has_table_privilege(current_user, format('bridging_lis.%I', t.tablename), 'TRUNCATE') AS can_truncate
FROM pg_tables t
WHERE t.schemaname = 'bridging_lis'
  AND t.tablename IN (
      'registration',
      'registration_mapping',
      'ordered_item',
      'demographics'
  )
ORDER BY t.tablename;

-- ----------------------------------------------------------------------------
-- 6. Statistik kardinalitas kolom kunci (tanpa scan; dari pg_stats)
-- ----------------------------------------------------------------------------
SELECT
    tablename,
    attname,
    null_frac,
    n_distinct,
    most_common_vals,
    most_common_freqs
FROM pg_stats
WHERE schemaname = 'bridging_lis'
  AND tablename IN (
      'registration',
      'registration_mapping',
      'ordered_item',
      'demographics'
  )
  AND attname IN (
      'order_number',
      'visite_number_reference',
      'order_item_id',
      'sts_delete',
      'sysdatetime',
      'order_item_datetime',
      'service_unit_id',
      'patient_id',
      'gender_id',
      'guarantor_name',
      'doctor_id',
      'ward_id',
      'email',
      'phone_number'
  )
ORDER BY tablename, attname;

-- ----------------------------------------------------------------------------
-- 7. EXPLAIN query discovery (fetch_changed_order_refs) — window 1 hari
--    ANALYZE menjalankan SELECT nyata (baca saja); hapus ANALYZE bila ingin
--    plan tanpa eksekusi.
-- ----------------------------------------------------------------------------
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT
    rm.visite_number_reference AS no_pendaftaran,
    MAX(oi.sysdatetime)        AS max_sysdatetime
FROM bridging_lis.ordered_item oi
INNER JOIN bridging_lis.registration_mapping rm
    ON rm.order_number = oi.order_number
INNER JOIN bridging_lis.registration r
    ON r.order_number = oi.order_number
WHERE oi.sts_delete = '0'
  AND oi.sysdatetime >= ((now() - interval '1 day')::timestamp)
  AND rm.visite_number_reference IS NOT NULL
  AND COALESCE(CAST(r.service_unit_id AS TEXT), '') NOT IN ('101130101', '101070201')
GROUP BY rm.visite_number_reference
HAVING MAX(oi.sysdatetime) > ((now() - interval '1 day')::timestamp)
ORDER BY MAX(oi.sysdatetime) ASC, rm.visite_number_reference ASC
LIMIT 500;

-- ----------------------------------------------------------------------------
-- 8. EXPLAIN query header batch (fetch_orders_by_reg_nos) — ganti 3 nilai IN
--    dengan nomor pendaftaran nyata dari hasil query #7.
-- ----------------------------------------------------------------------------
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT
    rm.visite_number_reference AS no_pendaftaran,
    rm.patient_id_string       AS patient_id,
    d.patient_name,
    d.gender_id,
    d.date_of_birth,
    d.patient_address,
    d.city_name,
    d.phone_number,
    d.email,
    rm.service_unit_id         AS rm_service_unit_id,
    r.ward_id,
    r.ward_name,
    r.doctor_id,
    r.doctor_name,
    r.order_datetime,
    r.diagnosa,
    r.guarantor_name,
    r.visit_number,
    r.order_number
FROM bridging_lis.registration r
LEFT JOIN bridging_lis.demographics d
    ON d.patient_id = r.patient_id
LEFT JOIN bridging_lis.registration_mapping rm
    ON r.order_number = rm.order_number
WHERE d.patient_name IS NOT NULL
  AND rm.visite_number_reference IN ('REG-A', 'REG-B', 'REG-C');

-- ----------------------------------------------------------------------------
-- 9. EXPLAIN query item batch (fetch_orders_by_reg_nos) — ganti nilai IN.
-- ----------------------------------------------------------------------------
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT
    rm.visite_number_reference AS no_pendaftaran,
    oi.order_item_id,
    oi.order_item_name,
    oi.order_item_datetime,
    oi.sysdatetime
FROM bridging_lis.ordered_item oi
INNER JOIN bridging_lis.registration_mapping rm
    ON rm.order_number = oi.order_number
WHERE rm.visite_number_reference IN ('REG-A', 'REG-B', 'REG-C')
  AND oi.sts_delete = '0'
ORDER BY oi.sysdatetime ASC, oi.order_item_id ASC;

-- ----------------------------------------------------------------------------
-- 10. Rekap master ruangan & unit lab (bahan lis.mst_ruangan / lis.mst_unit_lab)
--     Query scan penuh per grup; jalankan di luar jam sibuk. Hapus tanda "--"
--     pada baris tanggal bila ingin membatasi window (mis. 90 hari).
-- ----------------------------------------------------------------------------
SELECT
    BTRIM(r.ward_id::text) AS kd_ruangan,
    BTRIM(r.ward_name)     AS nm_ruangan,
    COUNT(*)::bigint       AS jml_order,
    MIN(r.order_datetime)  AS first_seen,
    MAX(r.order_datetime)  AS last_seen
FROM bridging_lis.registration r
WHERE r.ward_id IS NOT NULL
  AND BTRIM(COALESCE(r.ward_name, '')) <> ''
  -- AND r.order_datetime >= (now() - interval '90 days')
GROUP BY 1, 2
ORDER BY 1, jml_order DESC;

SELECT
    BTRIM(rm.service_unit_id::text) AS kd_unit,
    COUNT(*)::bigint                AS jml_order,
    MIN(r.order_datetime)           AS first_seen,
    MAX(r.order_datetime)           AS last_seen
FROM bridging_lis.registration_mapping rm
JOIN bridging_lis.registration r ON r.order_number = rm.order_number
WHERE rm.service_unit_id IS NOT NULL
  AND BTRIM(rm.service_unit_id::text) <> ''
  -- AND r.order_datetime >= (now() - interval '90 days')
GROUP BY 1
ORDER BY 2 DESC;

COMMIT;
