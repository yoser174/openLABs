\set ON_ERROR_STOP on

DO $$
DECLARE
  v_raised boolean := false;
BEGIN
  BEGIN
    PERFORM lis.fn_next_document_number(1, '__kind_tidak_ada__');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
  END;
  ASSERT v_raised, 'kind tidak terdaftar harus raise exception';
END
$$;

DO $$
DECLARE
  v_raised boolean := false;
BEGIN
  IF EXISTS (SELECT 1 FROM lis.penomoran_templates WHERE kind = 'nolab') THEN
    RAISE NOTICE 'template nolab sudah diisi, test template dilewati';
    RETURN;
  END IF;

  BEGIN
    PERFORM lis.fn_next_document_number(1, 'nolab');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
  END;
  ASSERT v_raised, 'template kosong harus raise dan tidak menaikkan counter';
END
$$;
