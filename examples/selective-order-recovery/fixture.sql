CREATE TABLE orders (
    order_id integer PRIMARY KEY,
    item text NOT NULL,
    amount_cents integer NOT NULL CHECK (amount_cents >= 0),
    status text NOT NULL CHECK (status IN ('paid', 'shipped'))
);

INSERT INTO orders VALUES
    (101, 'Desk lamp', 3200, 'paid'),
    (102, 'Notebook', 800, 'paid');
