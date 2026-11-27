-- Jalankan setelah data penomoran dimuat.
-- Tabel live tidak punya organisasi_id (satu baris), sedangkan fungsi baru memakai org eksplisit.

ALTER TABLE lis.penomoran ADD COLUMN IF NOT EXISTS organisasi_id integer;
UPDATE lis.penomoran SET organisasi_id = 1 WHERE organisasi_id IS NULL;
ALTER TABLE lis.penomoran ALTER COLUMN organisasi_id SET DEFAULT 1;
ALTER TABLE lis.penomoran ALTER COLUMN organisasi_id SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'lis.penomoran'::regclass AND contype = 'p'
  ) THEN
    ALTER TABLE lis.penomoran ADD CONSTRAINT penomoran_pkey PRIMARY KEY (organisasi_id);
  END IF;
END
$$;

ALTER TABLE lis.penomoran OWNER TO lis_owner;
GRANT SELECT, INSERT, UPDATE, DELETE ON lis.penomoran TO lis_app;
