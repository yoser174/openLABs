-- 0051_restore_infinity_master_billable_flags.sql
-- Perbaikan flag master lis.infinity_test_master yang tertimpa sync_test_uses.
-- tTests.Use=2 bukan penanda panel header; baris RECAP Use=2 yang dipaksa
-- is_calculated=true/is_billable=false dikembalikan ke default billable.
-- Cache fact CPRR ditandai stale agar hitungan reportable dihitung ulang.

BEGIN;

SET LOCAL lock_timeout = '10s';

UPDATE lis.infinity_test_master
SET is_calculated = false,
    is_billable = true,
    updated_by = 'migration_0051',
    updated_at = CURRENT_TIMESTAMP
WHERE source = 'RECAP'
  AND infinity_test_use = 2
  AND is_calculated = true
  AND is_billable = false;

UPDATE lis.cprr_period_state
SET fact_stale = true;

COMMIT;
