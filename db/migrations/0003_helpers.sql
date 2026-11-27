-- Helper baca yang menggantikan rumus/query duplikat di Delphi.
-- Boleh dijalankan sebelum tabel dimigrasikan; body SQL divalidasi saat dipanggil.
SET check_function_bodies = off;

CREATE OR REPLACE FUNCTION lis.fn_patient_age(
  p_dob date,
  p_on  date DEFAULT current_date
) RETURNS TABLE (years int, months int, days int)
LANGUAGE sql
STABLE
AS $fn$
  SELECT EXTRACT(YEAR  FROM age(p_on, p_dob))::int,
         EXTRACT(MONTH FROM age(p_on, p_dob))::int,
         EXTRACT(DAY   FROM age(p_on, p_dob))::int;
$fn$;

-- Paritas dengan query lama: urutan flag, tanpa filter umur (umur hanya memengaruhi urutan).
CREATE OR REPLACE FUNCTION lis.fn_normal_range(
  p_test_id          bigint,
  p_jenis_kelamin_id int
) RETURNS TABLE (
  nilai_min  text,
  nilai_max  text,
  rujukan    text,
  keterangan text,
  flg_auto   text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = lis, pg_catalog
AS $fn$
DECLARE
  v_min  text;
  v_max  text;
  v_ruj  text;
  v_ket  text;
  v_auto text;
BEGIN
  SELECT n.nilai_min::text, n.nilai_max::text, n.rujukan::text,
         n.keterangan::text, n.flg_auto::text
    INTO v_min, v_max, v_ruj, v_ket, v_auto
    FROM nilai_normal n
   WHERE n.test_id = p_test_id
     AND n.jenis_kelamin_id = p_jenis_kelamin_id
   ORDER BY n.flg_kelamin_umur DESC, n.flg_umur DESC,
            n.flg_kelamin DESC, n.flg_text DESC
   LIMIT 1;

  IF NOT FOUND THEN
    v_min := '0';
    v_max := '0';
    v_ruj := '';
    v_ket := '';
    v_auto := 'N';
  END IF;

  RETURN QUERY SELECT v_min, v_max, v_ruj, v_ket, v_auto;
END
$fn$;

CREATE OR REPLACE FUNCTION lis.fn_test_price(
  p_test_id       bigint,
  p_urgency_id    int DEFAULT 1,
  p_tipe_pasien_id int DEFAULT 1
) RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = lis, pg_catalog
AS $fn$
  SELECT coalesce(
           (SELECT h.harga
              FROM harga h
             WHERE h.test_id = p_test_id
               AND h.urgency_id = p_urgency_id
               AND h.tipe_pasien_id = p_tipe_pasien_id
             LIMIT 1),
           0)::numeric;
$fn$;

ALTER FUNCTION lis.fn_patient_age(date, date) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_normal_range(bigint, int) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_test_price(bigint, int, int) OWNER TO lis_owner;

REVOKE ALL ON FUNCTION lis.fn_patient_age(date, date) FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.fn_normal_range(bigint, int) FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.fn_test_price(bigint, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lis.fn_patient_age(date, date) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_normal_range(bigint, int) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_test_price(bigint, int, int) TO lis_app;
