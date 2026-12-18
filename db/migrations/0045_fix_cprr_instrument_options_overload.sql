-- ============================================================================
-- 0045: bersihkan overload lama fn_cprr_instrument_options yang membuat
-- pemanggilan 1 argumen menjadi ambigu ("function ... is not unique").
--
-- Fungsi kanonik dari 0041/0044: (p_group_code text, p_periode varchar DEFAULT '')
-- Overload lama 1 argumen (mis. dari 0033 atau sisa deploy lama) di-drop semua.
-- Aman diulang: kalau hanya fungsi kanonik yang tersisa, loop tidak menghapus apa pun.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '10s';

DO $fix$
DECLARE
  v_keep oid := to_regprocedure('lis.fn_cprr_instrument_options(text,character varying)');
  r record;
BEGIN
  IF v_keep IS NULL THEN
    RAISE EXCEPTION 'Fungsi kanonik lis.fn_cprr_instrument_options(text, character varying) tidak ditemukan; jalankan 0044 dulu.';
  END IF;

  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'lis'
      AND p.proname = 'fn_cprr_instrument_options'
      AND p.oid <> v_keep
  LOOP
    EXECUTE format('DROP FUNCTION %s', r.sig);
  END LOOP;
END
$fix$;

GRANT EXECUTE ON FUNCTION lis.fn_cprr_instrument_options(text, character varying) TO lis_app;

COMMIT;
