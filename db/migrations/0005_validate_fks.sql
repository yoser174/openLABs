-- Validasi foreign key yang dibuat NOT VALID setelah data dimuat.
-- Jika ada baris orphan, migration berhenti dengan exception agar tidak dilanjutkan
-- ke cutover aplikasi.

DO $$
DECLARE
  r record;
  v_bad int := 0;
BEGIN
  FOR r IN
    SELECT conrelid::regclass AS tbl, conname
      FROM pg_constraint
     WHERE contype = 'f'
       AND NOT convalidated
       AND connamespace = 'lis'::regnamespace
  LOOP
    BEGIN
      EXECUTE format('ALTER TABLE %s VALIDATE CONSTRAINT %I', r.tbl, r.conname);
    EXCEPTION WHEN OTHERS THEN
      v_bad := v_bad + 1;
      RAISE WARNING 'FK % gagal divalidasi: %', r.conname, SQLERRM;
    END;
  END LOOP;

  IF v_bad > 0 THEN
    RAISE EXCEPTION '% foreign key gagal divalidasi; perbaiki data orphan', v_bad;
  END IF;
END
$$;
