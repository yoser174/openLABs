-- 0036_simrs_master.sql
-- Master rekap dari SIMRS (bridging_lis) untuk dipakai sebagai master OpenLab:
--   lis.mst_unit_lab : kd_unit + nama kanonik (sumber registration_mapping.
--                      service_unit_id; nama TIDAK tersimpan di SIMRS sehingga
--                      diisi dari mapping aplikasi, NULL = perlu review)
--   lis.mst_ruangan  : kd_ruangan + nama kanonik (sumber registration.ward_id),
--                      dengan parent_kd_unit -> lis.mst_unit_lab.kd_unit.
--                      Jadi ruangan adalah ANAK dari unit lab (mis. 451 IGD
--                      adalah anak dari 460 Lab 24 Jam).
--
-- Aturan sync (task TASKS/simrs_master_sync):
--   * nama kanonik (nm_ruangan / nm_unit) dan parent_kd_unit TIDAK pernah
--     ditimpa; sync hanya mengisinya bila masih NULL.
--   * nm_simrs menyimpan ejaan terakhir dari SIMRS untuk perbandingan.
--   * first_seen/last_seen/jml_order hanya statistik penggunaan.
--
-- IDEMPOTENT: aman dijalankan ulang. Tanpa rewrite/lock tabel besar karena
-- hanya CREATE TABLE baru.

BEGIN;

SET search_path TO lis, public;
SET LOCAL lock_timeout = '10s';

-- ============================================================================
-- 1. Master unit lab (induk)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.mst_unit_lab (
  kd_unit    varchar(20)  PRIMARY KEY,
  nm_unit    varchar(150),
  aktif      boolean      NOT NULL DEFAULT true,
  sumber     varchar(20)  NOT NULL DEFAULT 'SIMRS',
  jml_order  bigint       NOT NULL DEFAULT 0,
  first_seen timestamp,
  last_seen  timestamp,
  synced_at  timestamptz  NOT NULL DEFAULT now()
);

COMMENT ON TABLE  lis.mst_unit_lab IS 'Master unit lab; nm_unit NULL berarti kode SIMRS belum dipetakan.';
COMMENT ON COLUMN lis.mst_unit_lab.kd_unit IS 'registration_mapping.service_unit_id di SIMRS (bridging_lis).';
COMMENT ON COLUMN lis.mst_unit_lab.nm_unit IS 'Nama kanonik; tidak ditimpa oleh sync.';

-- Struktur awal unit yang sudah dikenal bridge; sync hanya menambah statistik.
-- DO NOTHING = aman diulang dan tidak menimpa nama kanonik yang sudah diedit.
INSERT INTO lis.mst_unit_lab (kd_unit, nm_unit, sumber)
VALUES
  ('460', 'Lab 24 Jam',        'SEED'),
  ('456', 'Lab Induk IRJ',     'SEED'),
  ('457', 'Lab Induk IRNA',    'SEED'),
  ('458', 'Lab Induk IGH',     'SEED'),
  ('459', 'Lab MCU',           'SEED'),
  ('400143156', 'Glukometer (POCT)', 'SEED')
ON CONFLICT (kd_unit) DO NOTHING;

-- ============================================================================
-- 2. Master ruangan (anak dari unit lab)
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.mst_ruangan (
  kd_ruangan      varchar(20)  PRIMARY KEY,
  nm_ruangan      varchar(150) NOT NULL,
  nm_simrs        varchar(150),
  parent_kd_unit  varchar(20)  REFERENCES lis.mst_unit_lab(kd_unit),
  aktif           boolean      NOT NULL DEFAULT true,
  sumber          varchar(20)  NOT NULL DEFAULT 'SIMRS',
  jml_order       bigint       NOT NULL DEFAULT 0,
  first_seen      timestamp,
  last_seen       timestamp,
  synced_at       timestamptz  NOT NULL DEFAULT now()
);

-- Index + komentar parent_kd_unit + seed 451 IGD ada di
-- 0037_ward_unit_hierarchy.sql: database yang sudah memakai 0036 versi lama
-- belum punya kolom itu, jadi 0036 tidak boleh menyentuhnya. Jalankan 0036
-- lalu 0037 (init-db melakukan keduanya berurutan).

COMMENT ON TABLE  lis.mst_ruangan IS 'Master ruangan/ward; anak dari lis.mst_unit_lab lewat parent_kd_unit.';
COMMENT ON COLUMN lis.mst_ruangan.kd_ruangan IS 'registration.ward_id di SIMRS (bridging_lis).';
COMMENT ON COLUMN lis.mst_ruangan.nm_ruangan IS 'Nama kanonik; tidak ditimpa oleh sync.';

-- ============================================================================
-- 3. Ownership + grant (lis_app: baca + upsert, tanpa DELETE)
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.mst_unit_lab OWNER TO lis_owner;
    ALTER TABLE lis.mst_ruangan  OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT, INSERT, UPDATE ON lis.mst_unit_lab TO lis_app;
    GRANT SELECT, INSERT, UPDATE ON lis.mst_ruangan  TO lis_app;
  END IF;
END
$$;

COMMIT;
