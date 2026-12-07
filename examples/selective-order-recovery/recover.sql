-- Run in the original database. missing-order.csv holds only order 101.
BEGIN;
CREATE TEMP TABLE recovered (LIKE orders INCLUDING ALL) ON COMMIT DROP;
\copy recovered (order_id, item, amount_cents, status) FROM 'missing-order.csv' WITH (FORMAT csv)

INSERT INTO orders (order_id, item, amount_cents, status)
SELECT order_id, item, amount_cents, status
FROM recovered WHERE order_id = 101
ON CONFLICT (order_id) DO NOTHING;

-- An identical retry succeeds. An occupied ID with different data needs review.
DO $$
BEGIN
    IF (SELECT count(*) FROM recovered) <> 1 OR NOT EXISTS (
        SELECT FROM recovered r JOIN orders o USING (order_id)
        WHERE r.order_id = 101
          AND (r.item, r.amount_cents, r.status) = (o.item, o.amount_cents, o.status)
    ) THEN
        RAISE EXCEPTION 'Order 101 could not be recovered exactly';
    END IF;
END;
$$;
COMMIT;
