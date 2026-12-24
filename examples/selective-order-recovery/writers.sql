-- A new client supplies delivery. The rollback client still omits the column.
INSERT INTO orders VALUES (104, 'Marker', 350, 'paid', 'ship');
INSERT INTO orders (order_id, item, amount_cents, status)
    VALUES (105, 'Pencil', 100, 'paid');

BEGIN;
ALTER TABLE orders ALTER COLUMN delivery DROP DEFAULT;
DO $$
DECLARE
    failed_column text;
BEGIN
    IF (SELECT delivery FROM orders WHERE order_id = 104) IS DISTINCT FROM 'ship'
       OR (SELECT delivery FROM orders WHERE order_id = 105) IS DISTINCT FROM 'pickup' THEN
        RAISE EXCEPTION 'Delivery changed across app rollback';
    END IF;
    BEGIN
        INSERT INTO orders (order_id, item, amount_cents, status)
            VALUES (106, 'Cable', 500, 'paid');
        RAISE EXCEPTION 'Old writer unexpectedly succeeded';
    EXCEPTION WHEN not_null_violation THEN
        GET STACKED DIAGNOSTICS failed_column = COLUMN_NAME;
        IF failed_column <> 'delivery' THEN RAISE; END IF;
        RAISE NOTICE 'Old writer rejected on %: %', failed_column, SQLSTATE;
    END;
END;
$$;
-- Keep the compatibility default for the next write.
ROLLBACK;
