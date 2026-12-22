#!/usr/bin/env bash
# Rebuild the "gphms_sql" folder on the device from the repo's supabase/
# directory, so the user can run the scripts in the Supabase SQL editor.
#
#   1_schema.sql          tables, RLS, realtime, invoice numbering
#   2_seed_rooms.sql      32 rooms, 3 floors, 4 categories, extras
#   3_night_audit.sql     post_nightly_room_charges() + pg_cron schedule
#   4_seed_staff.sql      staff rows (id must match auth.users.id)
#   5_storage.sql         private buckets + storage policies
#   6_grants.sql          function grants
#   7_fix_rls.sql         RLS corrections
#   8_admin_fixes.sql     admin policy corrections
#   9_gstin_check.sql     GSTIN check-digit constraint
#  10_security_fixes.sql  room DELETE, last-admin guard, receipt numbers, …
#  11_expense.sql        hotel expenses ledger
#  12_cash_handover.sql  property GST switch + daily cash handover to owner
#  all.sql                1 + 2 + 3 + 4 + 5 + 6 + 7 + 8 + 9 + 10 + 11 + 12
set -euo pipefail

REPO="${1:-/root/gphms}"
DEST="${2:-/sdcard/Download/gphms_sql}"

mkdir -p "$DEST"

copy() { # copy <src> <dest-name>
  cp "$REPO/supabase/$1" "$DEST/$2"
  echo "  $2"
}

echo "==> writing $DEST"
copy schema.sql            1_schema.sql
copy seed_rooms.sql        2_seed_rooms.sql
copy night_audit.sql       3_night_audit.sql
copy seed_staff.sql        4_seed_staff.sql
copy storage_policies.sql  5_storage.sql
cp "$REPO/supabase/grants.sql" "$DEST/6_grants.sql" 2>/dev/null || true
cp "$REPO/supabase/fix_rls.sql" "$DEST/7_fix_rls.sql" 2>/dev/null || true
copy admin_fixes.sql       8_admin_fixes.sql
copy gstin_check.sql       9_gstin_check.sql
copy security_fixes.sql   10_security_fixes.sql
copy expense.sql          11_expense.sql
copy 12_cash_handover.sql 12_cash_handover.sql

echo "==> building all.sql"
{
  for f in 1_schema.sql 2_seed_rooms.sql 3_night_audit.sql 4_seed_staff.sql \
           5_storage.sql 6_grants.sql 7_fix_rls.sql 8_admin_fixes.sql \
           9_gstin_check.sql 10_security_fixes.sql 11_expense.sql \
           12_cash_handover.sql; do
    [ -f "$DEST/$f" ] || continue
    echo ""
    echo "-- ==========================================================================="
    echo "-- $f"
    echo "-- ==========================================================================="
    cat "$DEST/$f"
  done
} > "$DEST/all.sql"

chmod 644 "$DEST"/*.sql
ls -la "$DEST"
echo "==> done"
