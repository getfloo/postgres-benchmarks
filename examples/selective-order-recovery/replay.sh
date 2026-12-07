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

sql original -f "$example/recover.sql"
orders original 'true' > first-recovery
diff -u "$example/expected.txt" first-recovery
sql original -f "$example/recover.sql"
orders original 'true' > second-recovery
diff -u first-recovery second-recovery

local_pg dropdb recovery_copy
[[ "$(sql postgres -c "SELECT count(*) FROM pg_database WHERE datname = 'recovery_copy'")" == 0 ]]
orders original 'true' > after-cleanup
diff -u first-recovery after-cleanup
cat after-cleanup
echo "PASS: recovered 101, kept the update to 102 and the newer order 103."
echo "PASS: retry preserved all rows; removing the recovery copy left the original readable."
