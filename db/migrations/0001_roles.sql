-- Jalankan sekali per cluster sebagai superuser.
-- Password lis_app di-set manual, jangan disimpan di repo:
--   ALTER ROLE lis_app PASSWORD '...';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_owner') THEN
    CREATE ROLE lis_owner NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lis_app') THEN
    CREATE ROLE lis_app LOGIN;
  END IF;
END
$$;

CREATE SCHEMA IF NOT EXISTS lis AUTHORIZATION lis_owner;

REVOKE ALL ON SCHEMA lis FROM PUBLIC;
GRANT USAGE ON SCHEMA lis TO lis_app;

ALTER DEFAULT PRIVILEGES FOR ROLE lis_owner IN SCHEMA lis
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO lis_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lis_owner IN SCHEMA lis
  GRANT USAGE, SELECT ON SEQUENCES TO lis_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lis_owner IN SCHEMA lis
  GRANT EXECUTE ON FUNCTIONS TO lis_app;

-- Dipakai fn_login pada tahap berikutnya. Dipasang di lis agar SECURITY DEFINER
-- dengan search_path = lis, pg_catalog tetap bisa memanggil crypt()/gen_salt().
CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA lis;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM pg_extension e
      JOIN pg_namespace n ON n.oid = e.extnamespace
     WHERE e.extname = 'pgcrypto' AND n.nspname <> 'lis'
  ) THEN
    ALTER EXTENSION pgcrypto SET SCHEMA lis;
  END IF;
END
$$;

-- Data live memakai zona waktu UTC+7 (server MySQL Asia/Bangkok).
-- Samakan default sesi agar date/timestamp dan reset penomoran konsisten.
ALTER ROLE lis_owner SET timezone = 'Asia/Jakarta';
ALTER ROLE lis_app   SET timezone = 'Asia/Jakarta';
