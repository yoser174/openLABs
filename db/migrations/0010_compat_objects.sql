-- Padanan PostgreSQL untuk view/trigger MySQL yang dipakai aplikasi.
-- Trigger t_worklist_print di MySQL juga menulis ke worklist_print, tetapi tabel itu
-- tidak ada di database live; bagian worklist_order_create tetap dipertahankan.

CREATE OR REPLACE VIEW lis.v_critical_mon AS
SELECT rd.id AS nomor,
       p.nama AS nama_pasien,
       ap.nama AS asal,
       d.nama AS dokter,
       rd.test_nm AS test,
       rd.result_value AS hasil,
       rd.test_cd AS test_code,
       rd.id || rd.test_cd AS id
  FROM lis.result_detail rd
  LEFT JOIN lis.order_header oh ON rd.id = oh.nomor
  LEFT JOIN lis.pasien p ON oh.pasien_id = p.id
  LEFT JOIN lis.asal_pasien ap ON oh.asal_pasien_id = ap.id
  LEFT JOIN lis.dokter d ON oh.dokter_id = d.id
 WHERE rd.lapor_waktu IS NULL
   AND rd.lapor_user IS NULL
   AND rd.flag IN ('KRITIS HIGH', 'KRITIS LOW', 'KRITIS')
   AND rd.validate_on >= '20211129154000'
 ORDER BY oh.nomor DESC;

ALTER VIEW lis.v_critical_mon OWNER TO lis_owner;
GRANT SELECT ON lis.v_critical_mon TO lis_app;

CREATE OR REPLACE FUNCTION lis.tg_order_after_update() RETURNS trigger
LANGUAGE plpgsql
AS $fn$
BEGIN
  IF NEW.tanggal >= (LOCALTIMESTAMP - INTERVAL '3 days') THEN
    INSERT INTO lis.interface_order (id) VALUES (NEW.id);
  END IF;
  RETURN NEW;
END
$fn$;

ALTER FUNCTION lis.tg_order_after_update() OWNER TO lis_owner;

DROP TRIGGER IF EXISTS order_after_update ON lis.order_header;
CREATE TRIGGER order_after_update
  AFTER UPDATE ON lis.order_header
  FOR EACH ROW EXECUTE FUNCTION lis.tg_order_after_update();

CREATE OR REPLACE FUNCTION lis.tg_worklist_print() RETURNS trigger
LANGUAGE plpgsql
AS $fn$
BEGIN
  INSERT INTO lis.worklist_order_create (no_pendaftaran) VALUES (NEW.no_pendaftaran);
  RETURN NEW;
END
$fn$;

ALTER FUNCTION lis.tg_worklist_print() OWNER TO lis_owner;

DROP TRIGGER IF EXISTS t_worklist_print ON lis.worklist_header;
CREATE TRIGGER t_worklist_print
  AFTER INSERT ON lis.worklist_header
  FOR EACH ROW EXECUTE FUNCTION lis.tg_worklist_print();
