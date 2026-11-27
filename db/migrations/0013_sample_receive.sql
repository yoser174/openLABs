-- Tabel penerimaan sampel (Sample Receive).
-- sample_id = no_pendaftaran || kode tube, dipakai sebagai barcode sampel.

CREATE TABLE IF NOT EXISTS lis.sample_receive (
  sample_id      varchar(64) NOT NULL,
  no_pendaftaran varchar(12) NOT NULL,
  tube           varchar(50),
  user_id        integer,
  receive_dt     timestamp NOT NULL DEFAULT now(),
  CONSTRAINT pk_sample_receive PRIMARY KEY (sample_id)
);

CREATE INDEX IF NOT EXISTS idx_sample_receive_receive_dt
  ON lis.sample_receive (receive_dt);

CREATE INDEX IF NOT EXISTS idx_sample_receive_no_pendaftaran
  ON lis.sample_receive (no_pendaftaran);

GRANT SELECT, INSERT, UPDATE, DELETE ON lis.sample_receive TO lis_app;
