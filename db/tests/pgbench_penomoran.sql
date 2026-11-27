-- pgbench -c 32 -j 4 -T 60 -f db/tests/pgbench_penomoran.sql openlab
-- Prasyarat: penomoran_templates untuk 'nolab' sudah diisi dan row penomoran org 1 ada.
\set org_id 1

BEGIN;
SELECT lis.fn_next_document_number(:org_id, 'nolab');
COMMIT;
