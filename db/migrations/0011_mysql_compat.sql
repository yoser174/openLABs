-- Kompatibilitas fungsi MySQL yang masih dipakai SQL inline aplikasi.
-- Semua fungsi tinggal di schema lis supaya search_path lis_app langsung menemukannya.

BEGIN;

SET search_path = lis, pg_catalog;

-- ===== PASSWORD() =====
-- MySQL 4.1: '*' + UPPER(SHA1(SHA1(password))).
CREATE OR REPLACE FUNCTION lis.password(p_password text)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
SET search_path = lis, pg_catalog
AS $$
  SELECT '*' || upper(encode(digest(digest(p_password, 'sha1'), 'sha1'), 'hex'))
$$;

-- ===== DATE_FORMAT() =====
CREATE OR REPLACE FUNCTION lis.date_format(p_ts timestamp, p_fmt text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = pg_catalog
AS $$
DECLARE
  v_out   text := '';
  v_i     int  := 1;
  v_c     text;
  v_tok   text;
  v_year  int := extract(year  from p_ts)::int;
  v_month int := extract(month from p_ts)::int;
  v_day   int := extract(day   from p_ts)::int;
  v_hour  int := extract(hour  from p_ts)::int;
  v_min   int := extract(minute from p_ts)::int;
  v_sec   int := extract(second from p_ts)::int;
  v_dow   int := extract(dow    from p_ts)::int;  -- 0 = Minggu
  v_doy   int := extract(doy    from p_ts)::int;
  v_ms    text := lpad(extract(microseconds from p_ts)::int::text, 6, '0');
  v_months text[] := ARRAY['January','February','March','April','May','June',
                           'July','August','September','October','November','December'];
  v_days   text[] := ARRAY['Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'];
  v_suffix text;
BEGIN
  WHILE v_i <= length(p_fmt) LOOP
    v_c := substr(p_fmt, v_i, 1);
    IF v_c <> '%' THEN
      v_out := v_out || v_c;
      v_i := v_i + 1;
      CONTINUE;
    END IF;

    v_tok := substr(p_fmt, v_i + 1, 1);
    CASE v_tok
      WHEN 'Y' THEN v_out := v_out || to_char(v_year, 'FM0000');
      WHEN 'y' THEN v_out := v_out || to_char(v_year % 100, 'FM00');
      WHEN 'm' THEN v_out := v_out || to_char(v_month, 'FM00');
      WHEN 'c' THEN v_out := v_out || v_month::text;
      WHEN 'd' THEN v_out := v_out || to_char(v_day, 'FM00');
      WHEN 'e' THEN v_out := v_out || v_day::text;
      WHEN 'D' THEN
        v_suffix := CASE
          WHEN v_day IN (11, 12, 13) THEN 'th'
          WHEN v_day % 10 = 1 THEN 'st'
          WHEN v_day % 10 = 2 THEN 'nd'
          WHEN v_day % 10 = 3 THEN 'rd'
          ELSE 'th'
        END;
        v_out := v_out || v_day::text || v_suffix;
      WHEN 'H' THEN v_out := v_out || to_char(v_hour, 'FM00');
      WHEN 'k' THEN v_out := v_out || v_hour::text;
      WHEN 'h', 'I' THEN v_out := v_out || to_char(CASE WHEN v_hour % 12 = 0 THEN 12 ELSE v_hour % 12 END, 'FM00');
      WHEN 'l' THEN v_out := v_out || (CASE WHEN v_hour % 12 = 0 THEN 12 ELSE v_hour % 12 END)::text;
      WHEN 'i' THEN v_out := v_out || to_char(v_min, 'FM00');
      WHEN 's', 'S' THEN v_out := v_out || to_char(v_sec, 'FM00');
      WHEN 'f' THEN v_out := v_out || v_ms;
      WHEN 'p' THEN v_out := v_out || CASE WHEN v_hour < 12 THEN 'AM' ELSE 'PM' END;
      WHEN 'M' THEN v_out := v_out || v_months[v_month];
      WHEN 'b' THEN v_out := v_out || left(v_months[v_month], 3);
      WHEN 'W' THEN v_out := v_out || v_days[v_dow + 1];
      WHEN 'a' THEN v_out := v_out || left(v_days[v_dow + 1], 3);
      WHEN 'w' THEN v_out := v_out || v_dow::text;
      WHEN 'j' THEN v_out := v_out || to_char(v_doy, 'FM000');
      WHEN 'T' THEN v_out := v_out || to_char(v_hour, 'FM00') || ':' || to_char(v_min, 'FM00') || ':' || to_char(v_sec, 'FM00');
      WHEN 'r' THEN v_out := v_out || to_char(CASE WHEN v_hour % 12 = 0 THEN 12 ELSE v_hour % 12 END, 'FM00')
                              || ':' || to_char(v_min, 'FM00') || ':' || to_char(v_sec, 'FM00')
                              || CASE WHEN v_hour < 12 THEN ' AM' ELSE ' PM' END;
      WHEN '%' THEN v_out := v_out || '%';
      ELSE v_out := v_out || v_tok;
    END CASE;
    v_i := v_i + 2;
  END LOOP;

  RETURN v_out;
END
$$;

-- Timestamptz (now(), CURRENT_TIMESTAMP): pakai zona server aplikasi.
CREATE OR REPLACE FUNCTION lis.date_format(p_ts timestamptz, p_fmt text)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
SET search_path = lis, pg_catalog
AS $$
  SELECT lis.date_format(p_ts AT TIME ZONE 'Asia/Jakarta', p_fmt)
$$;

-- Teks: tiru parser MySQL. 'DD/MM/YYYY' memang menghasilkan NULL (perilaku live).
CREATE OR REPLACE FUNCTION lis.date_format(p_str text, p_fmt text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = lis, pg_catalog
AS $$
BEGIN
  IF p_str ~ '^\d{4}-\d{2}-\d{2}' THEN
    RETURN lis.date_format(p_str::timestamp, p_fmt);
  ELSIF p_str ~ '^\d{14}$' THEN
    RETURN lis.date_format(to_timestamp(p_str, 'YYYYMMDDHH24MISS')::timestamp, p_fmt);
  ELSIF p_str ~ '^\d{8}$' THEN
    RETURN lis.date_format(to_date(p_str, 'YYYYMMDD')::timestamp, p_fmt);
  END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN
  RETURN NULL;
END
$$;

-- ===== STR_TO_DATE() =====
-- Mendukung token numerik yang dipakai aplikasi: %Y %y %m %c %d %e %D %H %h %I %i %s %S %f %p
-- serta nama bulan (%M, %b). Input yang tidak cocok menghasilkan NULL seperti MySQL.
CREATE OR REPLACE FUNCTION lis.str_to_date(p_str text, p_fmt text)
RETURNS timestamp
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = pg_catalog
AS $$
DECLARE
  v_re     text := '';
  v_fields text[] := '{}';
  v_i      int := 1;
  v_fld    int;
  v_c      text;
  v_tok    text;
  v_parts  text[];
  v_val    text;
  v_year   int := 1970;
  v_month  int := 1;
  v_day    int := 1;
  v_hour   int := 0;
  v_min    int := 0;
  v_sec    int := 0;
  v_us     int := 0;
  v_ampm   text := '';
  v_months text[] := ARRAY['january','february','march','april','may','june',
                           'july','august','september','october','november','december'];
BEGIN
  WHILE v_i <= length(p_fmt) LOOP
    v_c := substr(p_fmt, v_i, 1);
    IF v_c = '%' THEN
      v_tok := substr(p_fmt, v_i + 1, 1);   -- case-sensitive seperti MySQL
      CASE v_tok
        WHEN 'Y' THEN v_re := v_re || '(\d{4})';                v_fields := v_fields || 'Y'::text;
        WHEN 'y' THEN v_re := v_re || '(\d{2})';                v_fields := v_fields || 'y'::text;
        WHEN 'm', 'c' THEN v_re := v_re || '(\d{1,2})';         v_fields := v_fields || 'm'::text;
        WHEN 'd', 'e' THEN v_re := v_re || '(\d{1,2})';         v_fields := v_fields || 'd'::text;
        WHEN 'D' THEN v_re := v_re || '(\d{1,2})(?:st|nd|rd|th)?'; v_fields := v_fields || 'd'::text;
        WHEN 'H', 'k' THEN v_re := v_re || '(\d{1,2})';         v_fields := v_fields || 'H'::text;
        WHEN 'h', 'I', 'l' THEN v_re := v_re || '(\d{1,2})';    v_fields := v_fields || 'h'::text;
        WHEN 'i' THEN v_re := v_re || '(\d{1,2})';              v_fields := v_fields || 'i'::text;
        WHEN 's', 'S' THEN v_re := v_re || '(\d{1,2})';         v_fields := v_fields || 's'::text;
        WHEN 'f' THEN v_re := v_re || '(\d{1,6})';              v_fields := v_fields || 'f'::text;
        WHEN 'p' THEN v_re := v_re || '(AM|PM|am|pm)';          v_fields := v_fields || 'p'::text;
        WHEN 'M' THEN v_re := v_re || '([A-Za-z]+)';            v_fields := v_fields || 'M'::text;
        WHEN 'b' THEN v_re := v_re || '([A-Za-z]+)';            v_fields := v_fields || 'M'::text;
        ELSE v_re := v_re || '\' || v_tok;
      END CASE;
      v_i := v_i + 2;
    ELSE
      IF v_c ~ '\s' THEN
        v_re := v_re || '\s+';
      ELSE
        v_re := v_re || regexp_replace(v_c, '([.^$*+?()\[\]{}|\\])', '\\\1', 'g');
      END IF;
      v_i := v_i + 1;
    END IF;
  END LOOP;

  v_parts := regexp_match(p_str, '^' || v_re || '$');
  IF v_parts IS NULL THEN
    RETURN NULL;
  END IF;

  FOR v_fld IN 1 .. coalesce(array_length(v_fields, 1), 0) LOOP
    v_val := v_parts[v_fld];
    CASE v_fields[v_fld]
      WHEN 'Y' THEN v_year  := v_val::int;
      WHEN 'y' THEN v_year  := 2000 + v_val::int;
      WHEN 'm' THEN v_month := v_val::int;
      WHEN 'd' THEN v_day   := v_val::int;
      WHEN 'H' THEN v_hour  := v_val::int;
      WHEN 'h' THEN v_hour  := v_val::int;
      WHEN 'i' THEN v_min   := v_val::int;
      WHEN 's' THEN v_sec   := v_val::int;
      WHEN 'f' THEN v_us    := rpad(v_val, 6, '0')::int;
      WHEN 'p' THEN v_ampm  := upper(v_val);
      WHEN 'M' THEN v_month := coalesce(array_position(v_months, lower(left(v_val, 3))), 1);
    END CASE;
  END LOOP;

  IF v_ampm = 'PM' AND v_hour < 12 THEN v_hour := v_hour + 12; END IF;
  IF v_ampm = 'AM' AND v_hour = 12 THEN v_hour := 0;  END IF;

  RETURN make_timestamp(v_year, v_month, v_day, v_hour, v_min, v_sec + v_us / 1000000.0);
EXCEPTION WHEN others THEN
  RETURN NULL;
END
$$;

-- ===== TIMESTAMPDIFF(unit, start, end) =====
-- MySQL memotong ke unit penuh (bukan pembulatan).
CREATE OR REPLACE FUNCTION lis.timestampdiff(p_unit text, p_start timestamptz, p_end timestamptz)
RETURNS bigint
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = pg_catalog
AS $$
DECLARE
  v_start timestamp := p_start AT TIME ZONE 'Asia/Jakarta';
  v_end   timestamp := p_end   AT TIME ZONE 'Asia/Jakarta';
  v_age   interval  := age(v_end, v_start);
  v_secs  numeric;
BEGIN
  CASE upper(p_unit)
    WHEN 'YEAR' THEN
      RETURN date_part('year', v_age)::bigint;
    WHEN 'QUARTER' THEN
      RETURN trunc((date_part('year', v_age) * 12 + date_part('month', v_age)) / 3)::bigint;
    WHEN 'MONTH' THEN
      RETURN (date_part('year', v_age) * 12 + date_part('month', v_age))::bigint;
    WHEN 'DAY' THEN
      RETURN (v_end::date - v_start::date)::bigint;
    WHEN 'HOUR', 'MINUTE', 'SECOND', 'MICROSECOND' THEN
      v_secs := extract(epoch from (v_end - v_start));
      RETURN CASE upper(p_unit)
        WHEN 'HOUR' THEN trunc(v_secs / 3600)::bigint
        WHEN 'MINUTE' THEN trunc(v_secs / 60)::bigint
        WHEN 'SECOND' THEN trunc(v_secs)::bigint
        ELSE trunc(v_secs * 1000000)::bigint
      END;
    ELSE
      RAISE EXCEPTION 'timestampdiff: unit % tidak didukung', p_unit;
  END CASE;
END
$$;

-- ===== SUBSTRING_INDEX(str, delim, count) =====
CREATE OR REPLACE FUNCTION lis.substring_index(p_str text, p_delim text, p_count int)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = pg_catalog
AS $$
DECLARE
  v_parts text[];
  v_n     int;
BEGIN
  IF p_count = 0 OR p_delim = '' THEN
    RETURN '';
  END IF;
  v_parts := string_to_array(p_str, p_delim);
  v_n := array_length(v_parts, 1);
  IF p_count > 0 THEN
    RETURN array_to_string(v_parts[1:least(p_count, v_n)], p_delim);
  END IF;
  RETURN array_to_string(v_parts[greatest(v_n + p_count + 1, 1):v_n], p_delim);
END
$$;

-- ===== LAST_INSERT_ID() =====
-- Semua PK hasil migrasi memakai identity, jadi lastval() cukup.
CREATE OR REPLACE FUNCTION lis.last_insert_id()
RETURNS bigint
LANGUAGE plpgsql
VOLATILE
SET search_path = pg_catalog
AS $$
BEGIN
  RETURN lastval();
EXCEPTION WHEN others THEN
  RETURN 0;
END
$$;

-- ===== owner + grant =====
ALTER FUNCTION lis.password(text)                              OWNER TO lis_owner;
ALTER FUNCTION lis.date_format(timestamp, text)                OWNER TO lis_owner;
ALTER FUNCTION lis.date_format(timestamptz, text)              OWNER TO lis_owner;
ALTER FUNCTION lis.date_format(text, text)                     OWNER TO lis_owner;
ALTER FUNCTION lis.str_to_date(text, text)                     OWNER TO lis_owner;
ALTER FUNCTION lis.timestampdiff(text, timestamptz, timestamptz) OWNER TO lis_owner;
ALTER FUNCTION lis.substring_index(text, text, int)            OWNER TO lis_owner;
ALTER FUNCTION lis.last_insert_id()                            OWNER TO lis_owner;

REVOKE ALL ON FUNCTION lis.password(text)                              FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.date_format(timestamp, text)                FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.date_format(timestamptz, text)              FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.date_format(text, text)                     FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.str_to_date(text, text)                     FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.timestampdiff(text, timestamptz, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.substring_index(text, text, int)            FROM PUBLIC;
REVOKE ALL ON FUNCTION lis.last_insert_id()                            FROM PUBLIC;

GRANT EXECUTE ON FUNCTION lis.password(text)                              TO lis_app;
GRANT EXECUTE ON FUNCTION lis.date_format(timestamp, text)                TO lis_app;
GRANT EXECUTE ON FUNCTION lis.date_format(timestamptz, text)              TO lis_app;
GRANT EXECUTE ON FUNCTION lis.date_format(text, text)                     TO lis_app;
GRANT EXECUTE ON FUNCTION lis.str_to_date(text, text)                     TO lis_app;
GRANT EXECUTE ON FUNCTION lis.timestampdiff(text, timestamptz, timestamptz) TO lis_app;
GRANT EXECUTE ON FUNCTION lis.substring_index(text, text, int)            TO lis_app;
GRANT EXECUTE ON FUNCTION lis.last_insert_id()                            TO lis_app;

ALTER ROLE lis_app SET search_path = lis, pg_catalog;

COMMIT;
