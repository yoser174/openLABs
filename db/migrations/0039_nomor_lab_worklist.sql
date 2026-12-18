-- 0039_nomor_lab_worklist.sql
-- Nomor lab pendek 10 digit untuk worklist_header:
--   YYMMDD + 4 digit urut harian (mulai 0001, reset saat ganti hari, WIB).
-- Digenerate otomatis saat data pendaftaran baru di-INSERT (bridge SIMRS /
-- script legacy), sehingga semua jalur insert mendapat nomor yang sama polanya.
-- Unik dijamin UNIQUE constraint; counter memakai satu baris per tanggal dan
-- satu UPDATE atomik, jadi aman untuk insert bersamaan.
--
-- IDEMPOTENT: aman dijalankan ulang.

BEGIN;

SET search_path TO lis, public;
SET LOCAL lock_timeout = '10s';

-- ============================================================================
-- 1. Kolom nomor lab
-- ============================================================================
ALTER TABLE lis.worklist_header
  ADD COLUMN IF NOT EXISTS nomor_lab varchar(10);

COMMENT ON COLUMN lis.worklist_header.nomor_lab IS
  'Nomor lab 10 digit: YYMMDD + 4 digit urut harian (reset tiap hari, WIB).';

-- ============================================================================
-- 2. Counter harian global
-- ============================================================================
CREATE TABLE IF NOT EXISTS lis.nomor_lab_counter (
  tanggal   date PRIMARY KEY,
  last_seq  integer NOT NULL DEFAULT 0 CHECK (last_seq >= 0)
);

COMMENT ON TABLE lis.nomor_lab_counter IS
  'Counter nomor lab harian global; baris baru per tanggal berarti reset ke 1.';

-- ============================================================================
-- 3. Generator atomik
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.fn_next_nomor_lab(
  p_tanggal date DEFAULT current_date
) RETURNS varchar(10)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_catalog
AS $fn$
DECLARE
  v_seq integer;
BEGIN
  INSERT INTO lis.nomor_lab_counter AS c (tanggal, last_seq)
  VALUES (p_tanggal, 1)
  ON CONFLICT (tanggal) DO UPDATE
    SET last_seq = c.last_seq + 1
  RETURNING last_seq INTO v_seq;

  IF v_seq > 9999 THEN
    RAISE EXCEPTION 'nomor lab harian habis untuk % (maksimum 9999)', p_tanggal
      USING ERRCODE = 'P0001';
  END IF;

  RETURN to_char(p_tanggal, 'YYMMDD') || lpad(v_seq::text, 4, '0');
END
$fn$;

-- ============================================================================
-- 4. Trigger BEFORE INSERT
-- ============================================================================
CREATE OR REPLACE FUNCTION lis.trg_worklist_header_nomor_lab()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_catalog
AS $fn$
BEGIN
  -- Hanya pendaftaran baru yang mendapat nomor. Re-upsert (ON CONFLICT) tidak
  -- boleh mengubah nomor lama atau menghabiskan nomor counter.
  IF nullif(btrim(coalesce(NEW.nomor_lab, '')), '') IS NULL
     AND NOT EXISTS (
       SELECT 1 FROM lis.worklist_header w
        WHERE w.no_pendaftaran = NEW.no_pendaftaran
     )
  THEN
    NEW.nomor_lab := lis.fn_next_nomor_lab(
      (now() AT TIME ZONE 'Asia/Jakarta')::date
    );
  END IF;
  RETURN NEW;
END
$fn$;

DROP TRIGGER IF EXISTS trg_worklist_header_nomor_lab ON lis.worklist_header;
CREATE TRIGGER trg_worklist_header_nomor_lab
  BEFORE INSERT ON lis.worklist_header
  FOR EACH ROW
  EXECUTE FUNCTION lis.trg_worklist_header_nomor_lab();

-- ============================================================================
-- 5. Proteksi unik + format
-- ============================================================================
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'lis.worklist_header'::regclass
       AND conname  = 'uq_worklist_header_nomor_lab'
  ) THEN
    ALTER TABLE lis.worklist_header
      ADD CONSTRAINT uq_worklist_header_nomor_lab UNIQUE (nomor_lab);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'lis.worklist_header'::regclass
       AND conname  = 'ck_worklist_header_nomor_lab_fmt'
  ) THEN
    ALTER TABLE lis.worklist_header
      ADD CONSTRAINT ck_worklist_header_nomor_lab_fmt
      CHECK (nomor_lab IS NULL OR nomor_lab ~ '^[0-9]{10}$');
  END IF;
END
$$;

-- ============================================================================
-- 6. Privileges
-- ============================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    ALTER TABLE lis.nomor_lab_counter OWNER TO lis_owner;
    ALTER FUNCTION lis.fn_next_nomor_lab(date) OWNER TO lis_owner;
    ALTER FUNCTION lis.trg_worklist_header_nomor_lab() OWNER TO lis_owner;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    GRANT SELECT ON lis.nomor_lab_counter TO lis_app;
    GRANT EXECUTE ON FUNCTION lis.fn_next_nomor_lab(date) TO lis_app;
  END IF;
END
$$;

REVOKE ALL ON FUNCTION lis.fn_next_nomor_lab(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.trg_worklist_header_nomor_lab() FROM PUBLIC;

COMMIT;
