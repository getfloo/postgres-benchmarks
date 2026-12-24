#!/usr/bin/env bash
set -euo pipefail

example=$(cd "$(dirname "$0")" && pwd)
pg_bin=$(pg_config --bindir)
work=$(mktemp -d /tmp/order-recovery.XXXXXXXX)
# Use only this cluster's private socket. Ignore caller connection and service settings.
local_pg() {
    env -i PATH="$pg_bin:$PATH" LC_ALL=C PGHOST="$work" PGPORT=5432 PGUSER=replay "$@"
}
cleanup() {
    if [[ -f "$work/cluster/postmaster.pid" ]]; then
        local_pg pg_ctl -D "$work/cluster" -m fast -w stop >/dev/null || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

local_pg initdb -D "$work/cluster" -U replay -A trust --no-locale -E UTF8 >/dev/null
local_pg pg_ctl -D "$work/cluster" -l "$work/postgres.log" \
    -o "-k $work -c listen_addresses=''" -w start >/dev/null
cd "$work"
local_pg createdb original
local_pg createdb recovery_copy
sql() {
    local database=$1
    shift
    local_pg psql -XqAt --set=ON_ERROR_STOP=1 --dbname="$database" "$@"
}
orders() {
    sql "$1" -c "SELECT order_id, item, amount_cents, status FROM orders WHERE $2 ORDER BY order_id"
}

sql original -f "$example/fixture.sql"
orders original 'order_id = 101' > expected-order
local_pg pg_dump -Fc -f before-delete.dump original
sql original -c "BEGIN;
    DELETE FROM orders WHERE order_id = 101;
    UPDATE orders SET status = 'shipped' WHERE order_id = 102;
    INSERT INTO orders VALUES (103, 'Book stand', 2100, 'paid');
    COMMIT;"
orders original 'true' > after-delete
diff -u "$example/after-delete.txt" after-delete

local_pg pg_restore --single-transaction --exit-on-error -d recovery_copy before-delete.dump
orders recovery_copy 'order_id = 101' > recovered-order
diff -u expected-order recovered-order
[[ "$(sql recovery_copy -c "SELECT count(*) FROM orders WHERE order_id = 103")" == 0 ]] || { echo "Unexpected new order in old copy" >&2; exit 1; }
sql recovery_copy -c "COPY (
    SELECT order_id, item, amount_cents, status FROM orders WHERE order_id = 101
) TO STDOUT WITH (FORMAT csv)" > missing-order.csv

# The pre-delete archive has four columns. The live schema now needs five.
# This store offered only pickup before the change.
sql original -c "ALTER TABLE orders ADD COLUMN delivery text NOT NULL DEFAULT 'pickup'
    CHECK (delivery IN ('pickup','ship'));
    UPDATE orders SET delivery='ship' WHERE order_id=103;"

# An occupied ID matching all four archived fields must still fail if delivery differs.
sql original -c "INSERT INTO orders VALUES (101, 'Desk lamp', 3200, 'paid', 'ship')"
if sql original -f "$example/recover.sql" > conflict.log 2>&1; then
    echo "Accepted conflicting delivery" >&2
    exit 1
fi
grep -q 'Order 101 could not be recovered exactly' conflict.log || { cat conflict.log >&2; exit 1; }
[[ "$(sql original -c 'SELECT delivery FROM orders WHERE order_id=101')" == ship ]]
# Remove only the synthetic collision to resume the missing-order case.
sql original -c "DELETE FROM orders WHERE order_id=101"
echo "PASS: conflicting delivery for 101 stopped the recovery."

sql original -f "$example/recover.sql"
orders original 'true' > first-recovery
diff -u "$example/expected.txt" first-recovery
sql original -f "$example/recover.sql"
orders original 'true' > second-recovery
diff -u first-recovery second-recovery
sql original -c 'SELECT order_id, delivery FROM orders ORDER BY order_id' > deliveries
printf '101|pickup\n102|pickup\n103|ship\n' | diff -u - deliveries

local_pg dropdb recovery_copy
[[ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname = 'recovery_copy'")" == 0 ]]
orders original 'true' > after-cleanup
diff -u first-recovery after-cleanup
cat after-cleanup
echo "PASS: recovered 101, kept the update to 102 and the newer order 103."
echo "PASS: retry preserved all rows; removing the recovery copy left the original readable."

# Run a new writer, then the old API again as a rollback. Never roll data back.
sql original -f "$example/writers.sql"
echo "PASS: old and new writers coexist. Removing the default too early rejected the rollback writer."

# Rehearse an export into an empty database without copying owners or grants.
# Only restore a trusted archive. This one was just created by the test.
local_pg pg_dump -Fc --no-privileges -f portable.dump original
local_pg createdb destination
local_pg pg_restore --no-owner --no-privileges --single-transaction -d destination portable.dump
all_rows='SELECT * FROM orders ORDER BY order_id'
sql original -c "$all_rows" > source-rows
sql destination -c "$all_rows" > imported-rows
diff -u source-rows imported-rows
[[ "$(sql destination -c 'SELECT count(*) FROM orders')" == 5 ]]
[[ "$(sql destination -c "INSERT INTO orders (order_id,item,amount_cents,status)
    VALUES (106,'Cable',500,'paid') RETURNING delivery")" == pickup ]]
[[ "$(sql original -c 'SELECT count(*) FROM orders WHERE order_id=106')" == 0 ]]
echo "PASS: five rows restored. Order 106 used the pickup default and exists only at the destination."
