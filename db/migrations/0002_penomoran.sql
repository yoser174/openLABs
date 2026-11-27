-- Penomoran: mapping statis + template token, pengganti LOCK TABLES + SQL dinamis dari data.
-- Token yang didukung: {YYYY} {YY} {MM} {DD} {YYYYMM} {YYMM} {YYYYMMDD} {YYMMDD}
-- Setelah dump, verifikasi nama kolom di penomoran_kind (pgloader bisa mengubah case).

CREATE TABLE IF NOT EXISTS lis.penomoran_kind (
  kind      text PRIMARY KEY,
  pf1_col   text NOT NULL,
  pf2_col   text NOT NULL,
  len_col   text NOT NULL,
  max_col   text NOT NULL,
  reset_col text NOT NULL,
  last_col  text NOT NULL
);

CREATE TABLE IF NOT EXISTS lis.penomoran_templates (
  kind    text PRIMARY KEY REFERENCES lis.penomoran_kind(kind) ON DELETE CASCADE,
  pf1_fmt text NOT NULL DEFAULT '',
  pf2_fmt text NOT NULL DEFAULT '',
  note    text
);

INSERT INTO lis.penomoran_kind (kind, pf1_col, pf2_col, len_col, max_col, reset_col, last_col)
VALUES
  ('nolab',    'pf1_nolab',    'pf2_nolab',    'nolab_length',    'nolab_max',    'reset_nolab',    'last_nolab'),
  ('noreg',    'pf1_noreg',    'pf2_noreg',    'noreg_length',    'noreg_max',    'reset_noreg',    'last_noreg'),
  ('nonota',   'pf1_nonota',   'pf2_nonota',   'nonota_length',   'nonota_max',   'reset_nonota',   'last_nonota'),
  ('nodokter', 'pf1_nodokter', 'pf2_nodokter', 'nodokter_length', 'nodokter_max', 'reset_nodokter', 'last_nodokter'),
  ('kuitansi', 'pf1_kuitansi', 'pf2_kuitansi', 'kuitansi_length', 'kuitansi_max', 'reset_kuitansi', 'last_kuitansi')
ON CONFLICT (kind) DO NOTHING;

-- Nilai dari penomoran live (satu organisasi).
INSERT INTO lis.penomoran_templates (kind, pf1_fmt, pf2_fmt, note)
VALUES
  ('nolab',    '',    '{YYMMDD}1', 'date_format(now(), %y%m%d1)'),
  ('noreg',    '406', '{YYMM}',    'prefix 406 + date_format(now(), %y%m)'),
  ('nonota',   '',    '{YYMMDD}',  'date_format(now(), %y%m%d)'),
  ('nodokter', '',    '',          'tanpa prefix/tanggal; nomor urut saja'),
  ('kuitansi', '',    '',          'tanpa prefix/tanggal; nomor urut saja')
ON CONFLICT (kind) DO UPDATE
  SET pf1_fmt = EXCLUDED.pf1_fmt,
      pf2_fmt = EXCLUDED.pf2_fmt,
      note    = EXCLUDED.note;

CREATE OR REPLACE FUNCTION lis.fn_render_pattern(p_pattern text, p_at timestamptz)
RETURNS text
LANGUAGE sql
STABLE
AS $fn$
  SELECT replace(
           replace(
             replace(
               replace(
                 replace(
                   replace(
                     replace(
                       replace(coalesce(p_pattern, ''), '{YYYYMMDD}', to_char(p_at, 'YYYYMMDD')),
                     '{YYYYMM}', to_char(p_at, 'YYYYMM')),
                   '{YYMMDD}', to_char(p_at, 'YYMMDD')),
                 '{YYMM}', to_char(p_at, 'YYMM')),
               '{YYYY}', to_char(p_at, 'YYYY')),
             '{YY}', to_char(p_at, 'YY')),
           '{MM}', to_char(p_at, 'MM')),
         '{DD}', to_char(p_at, 'DD'));
$fn$;

-- Satu statement UPDATE atomik: aman walau dipanggil di luar transaksi eksplisit.
-- reset_col diisi nilai max lama, sama dengan perilaku kode lama.
CREATE OR REPLACE FUNCTION lis.fn_next_document_number(
  p_org_id int,
  p_kind   text,
  p_at     timestamptz DEFAULT now()
) RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lis, pg_catalog
AS $fn$
DECLARE
  v_kind lis.penomoran_kind%ROWTYPE;
  v_pf1  text;
  v_pf2  text;
  v_max  bigint;
  v_len  int;
BEGIN
  SELECT * INTO v_kind FROM lis.penomoran_kind WHERE kind = p_kind;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'penomoran kind "%" tidak terdaftar', p_kind
      USING ERRCODE = 'P0001';
  END IF;

  SELECT pf1_fmt, pf2_fmt INTO v_pf1, v_pf2
    FROM lis.penomoran_templates WHERE kind = p_kind;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'template penomoran "%" belum diisi', p_kind
      USING ERRCODE = 'P0001';
  END IF;

  EXECUTE format($sql$
    UPDATE penomoran p
       SET %1$I = CASE
                    WHEN NULLIF(btrim((p.%2$I)::text), '') IS NULL THEN 1
                    WHEN NULLIF(btrim((p.%2$I)::text), '')::timestamptz::date <> $1::date THEN 1
                    ELSE p.%1$I + 1
                  END,
           %2$I = $2,
           %3$I = CASE
                    WHEN NULLIF(btrim((p.%2$I)::text), '') IS NULL THEN p.%1$I
                    WHEN NULLIF(btrim((p.%2$I)::text), '')::timestamptz::date <> $1::date THEN p.%1$I
                    ELSE p.%3$I
                  END
     WHERE p.organisasi_id = $3
     RETURNING p.%1$I, p.%4$I
  $sql$, v_kind.max_col, v_kind.last_col, v_kind.reset_col, v_kind.len_col)
  INTO v_max, v_len
  USING p_at, p_at, p_org_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'penomoran untuk organisasi_id % belum ada', p_org_id
      USING ERRCODE = 'P0001';
  END IF;

  RETURN coalesce(lis.fn_render_pattern(v_pf1, p_at), '')
      || coalesce(lis.fn_render_pattern(v_pf2, p_at), '')
      || lpad(v_max::text, greatest(coalesce(v_len, 1), length(v_max::text)), '0');
END
$fn$;

ALTER TABLE lis.penomoran_kind OWNER TO lis_owner;
ALTER TABLE lis.penomoran_templates OWNER TO lis_owner;
ALTER FUNCTION lis.fn_render_pattern(text, timestamptz) OWNER TO lis_owner;
ALTER FUNCTION lis.fn_next_document_number(int, text, timestamptz) OWNER TO lis_owner;

REVOKE ALL ON FUNCTION lis.fn_render_pattern(text, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.fn_next_document_number(int, text, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lis.fn_render_pattern(text, timestamptz) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.fn_next_document_number(int, text, timestamptz) TO lis_app;
GRANT SELECT ON lis.penomoran_kind, lis.penomoran_templates TO lis_app;
