-- 0040: Kembalikan tabel antrean worklist_print untuk tombol Start (auto print)
-- di form Worklist (UnitFOWorklist).
-- Tabel ini tidak ikut termigrasi dari MySQL (lihat catatan 0010), sehingga
-- QHdr gagal dengan "relasi worklist_print tidak ada".
-- Trigger t_worklist_print mengisi antrean dari setiap INSERT worklist_header,
-- sama seperti trigger MySQL aslinya; worklist_order_create tetap dipertahankan.

CREATE TABLE IF NOT EXISTS lis.worklist_print (
  no_pendaftaran varchar(12) PRIMARY KEY,
  nama           varchar(35),
  rujukan        varchar(255),
  no_urutlab     varchar(10),
  created_at     timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE lis.worklist_print OWNER TO lis_owner;
GRANT SELECT, INSERT, DELETE ON lis.worklist_print TO lis_app;

CREATE OR REPLACE FUNCTION lis.tg_worklist_print() RETURNS trigger
LANGUAGE plpgsql
AS $fn$
BEGIN
  INSERT INTO lis.worklist_order_create (no_pendaftaran) VALUES (NEW.no_pendaftaran);
  INSERT INTO lis.worklist_print (no_pendaftaran, nama, rujukan, no_urutlab)
  VALUES (NEW.no_pendaftaran, NEW.nama, NEW.rujukan, NEW.no_urutlab)
  ON CONFLICT (no_pendaftaran) DO UPDATE
    SET nama = EXCLUDED.nama,
        rujukan = EXCLUDED.rujukan,
        no_urutlab = EXCLUDED.no_urutlab;
  RETURN NEW;
END
$fn$;

ALTER FUNCTION lis.tg_worklist_print() OWNER TO lis_owner;
