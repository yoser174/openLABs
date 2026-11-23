-- Jalankan sekali pada database PostgreSQL SIMRS (schema bridging_lis) untuk
-- memastikan query discovery dan batch fetch berjalan murni dengan B-Tree index seek.

CREATE INDEX IF NOT EXISTS idx_oi_sts_sysdt_ordno
  ON bridging_lis.ordered_item (sts_delete, sysdatetime, order_number);

CREATE INDEX IF NOT EXISTS idx_rm_ordno_visite
  ON bridging_lis.registration_mapping (order_number, visite_number_reference);

CREATE INDEX IF NOT EXISTS idx_rm_visite_ordno
  ON bridging_lis.registration_mapping (visite_number_reference, order_number);
