-- 0037_ward_unit_hierarchy.sql
-- Koreksi hierarki master: ruangan adalah ANAK dari unit lab.
--   * tambah lis.mst_ruangan.parent_kd_unit -> lis.mst_unit_lab.kd_unit
--   * hapus lis.mst_unit_lab.parent_kd (relasi unit-ke-unit yang keliru)
--   * pindahkan 451 IGD dari tabel unit ke tabel ruangan, induk 460 Lab 24 Jam
--
-- Untuk database yang sudah menjalankan 0036 versi lama. Instalasi baru cukup
-- 0036 (skema sudah benar); 0037 tetap idempotent dan aman dijalankan di sana.
--
-- IDEMPOTENT: aman dijalankan ulang.

BEGIN;

SET search_path TO lis, public;
SET LOCAL lock_timeout = '10s';

-- ============================================================================
-- 1. Relasi ruangan -> unit lab
-- ============================================================================
ALTER TABLE lis.mst_ruangan
  ADD COLUMN IF NOT EXISTS parent_kd_unit varchar(20)
  REFERENCES lis.mst_unit_lab(kd_unit);

CREATE INDEX IF NOT EXISTS idx_mst_ruangan_parent_unit
  ON lis.mst_ruangan (parent_kd_unit);

COMMENT ON COLUMN lis.mst_ruangan.parent_kd_unit IS
  'Unit lab induk (mis. 451 IGD -> 460 Lab 24 Jam); tidak ditimpa oleh sync.';

-- ============================================================================
-- 2. Hapus hierarki unit-ke-unit yang keliru
-- ============================================================================
ALTER TABLE lis.mst_unit_lab DROP COLUMN IF EXISTS parent_kd;

-- 451 adalah kode ruangan (IGD), bukan unit lab. Statistiknya memang 0 karena
-- tidak pernah muncul di registration_mapping.service_unit_id.
DELETE FROM lis.mst_unit_lab WHERE kd_unit = '451';

-- ============================================================================
-- 3. Pastikan 451 IGD ada sebagai ruangan anak 460 Lab 24 Jam
-- ============================================================================
INSERT INTO lis.mst_ruangan (kd_ruangan, nm_ruangan, nm_simrs, parent_kd_unit, sumber)
VALUES ('451', 'IGD', 'IGD', '460', 'SEED')
ON CONFLICT (kd_ruangan) DO UPDATE SET
  parent_kd_unit = COALESCE(lis.mst_ruangan.parent_kd_unit, EXCLUDED.parent_kd_unit);

ANALYZE lis.mst_ruangan;
ANALYZE lis.mst_unit_lab;

COMMIT;
