-- ============================================================================
-- 0049: percepat detail Kinerja Dokter + index urutan (tgl_hasil, id)
--
-- fn_kinerja_detail sebelumnya memakai COUNT(*) OVER () + ORDER BY
-- tgl_hasil DESC, id DESC; window count memaksa seluruh baris range diproses
-- dan di-sort lebar (termasuk kolom worklist_header) sebelum LIMIT.
-- Rewrite: hitung total_count terpisah, lalu ambil halaman via index
-- (tgl_hasil, id) mundur + LIMIT/OFFSET.
--
-- Sekalian ANALYZE tabel cache/agregat 0048.
-- Aman diulang.
-- ============================================================================

BEGIN;

SET LOCAL lock_timeout = '15s';

CREATE INDEX IF NOT EXISTS idx_tlyn_hsl_lab_hasil_id
  ON lis.tlyn_hsl_lab (tgl_hasil, id);

CREATE OR REPLACE FUNCTION lis.fn_kinerja_detail(p_from timestamp without time zone, p_to timestamp without time zone, p_divisi character varying DEFAULT ''::character varying, p_dokter character varying DEFAULT ''::character varying, p_kd character varying DEFAULT ''::character varying, p_limit integer DEFAULT 500, p_offset integer DEFAULT 0)
 RETURNS TABLE(total_count bigint, no_pendaftaran_lab character varying, nama_pasien character varying, ruangan character varying, cara_bayar character varying, kd_tindakan character varying, nm_tindakan text, divisi character, tgl_daftar timestamp without time zone, tgl_tindakan timestamp without time zone, tgl_hasil timestamp without time zone, tat_menit numeric, nm_pelaksana character varying, userid character varying)
 LANGUAGE sql
 STABLE PARALLEL SAFE
 SET work_mem TO '32MB'
AS $function$
  WITH cnt AS (
    SELECT COUNT(*)::bigint AS total_count
    FROM lis.v_kinerja_validasi v
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
      AND (NULLIF(BTRIM(COALESCE(p_kd, '')), '') IS NULL
           OR v.kd_tindakan_periksa = BTRIM(p_kd))
  ),
  page AS (
    SELECT v.no_pendaftaran_lab::varchar(12) AS no_pendaftaran_lab,
           h.nama::varchar(35) AS nama_pasien,
           h.ruangan::varchar(255) AS ruangan,
           h.cara_bayar::varchar(35) AS cara_bayar,
           v.kd_tindakan_periksa::varchar(14) AS kd_tindakan,
           v.nm_tindakan,
           v.divisi::char(2) AS divisi,
           v.tgl_daftar,
           v.tgl_tindakan,
           v.tgl_hasil,
           v.tat_menit,
           v.nm_pelaksana::varchar(150) AS nm_pelaksana,
           v.userid::varchar(100) AS userid
    FROM lis.v_kinerja_validasi v
    LEFT JOIN lis.worklist_header h
      ON h.no_pendaftaran = v.no_pendaftaran_lab
    WHERE v.tgl_hasil >= p_from
      AND v.tgl_hasil < p_to
      AND (NULLIF(BTRIM(COALESCE(p_divisi, '')), '') IS NULL
           OR v.divisi = UPPER(BTRIM(p_divisi)))
      AND (NULLIF(BTRIM(COALESCE(p_dokter, '')), '') IS NULL
           OR v.nm_pelaksana = BTRIM(p_dokter))
      AND (NULLIF(BTRIM(COALESCE(p_kd, '')), '') IS NULL
           OR v.kd_tindakan_periksa = BTRIM(p_kd))
    ORDER BY v.tgl_hasil DESC, v.id DESC
    LIMIT GREATEST(p_limit, 1)
    OFFSET GREATEST(p_offset, 0)
  )
  SELECT c.total_count,
         p.no_pendaftaran_lab,
         p.nama_pasien,
         p.ruangan,
         p.cara_bayar,
         p.kd_tindakan,
         p.nm_tindakan,
         p.divisi,
         p.tgl_daftar,
         p.tgl_tindakan,
         p.tgl_hasil,
         p.tat_menit,
         p.nm_pelaksana,
         p.userid
  FROM cnt c
  CROSS JOIN page p;
$function$;

ANALYZE lis.test_master_kode_cache;
ANALYZE lis.tlyn_hsl_daily_agg;

ALTER FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) OWNER TO lis_owner;
GRANT EXECUTE ON FUNCTION lis.fn_kinerja_detail(timestamp, timestamp, varchar, varchar, varchar, integer, integer) TO lis_app;

COMMIT;
