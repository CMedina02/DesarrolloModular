BEGIN;

CREATE TABLE sales_folio_counters (
    business_id UUID PRIMARY KEY REFERENCES businesses(id) ON DELETE RESTRICT,
    last_number BIGINT NOT NULL CHECK (last_number > 0)
);

CREATE TABLE sales (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id     UUID NOT NULL REFERENCES businesses(id) ON DELETE RESTRICT,
    folio_number    BIGINT NOT NULL CHECK (folio_number > 0),
    seller_id       UUID NOT NULL,
    seller_name     VARCHAR(150) NOT NULL CHECK (length(btrim(seller_name)) > 0),
    idempotency_key UUID NOT NULL,
    request_hash    TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
    currency        CHAR(3) NOT NULL DEFAULT 'MXN' CHECK (currency = 'MXN'),
    total           NUMERIC(25, 2) NOT NULL CHECK (total >= 0 AND total <> 'NaN'::numeric),
    payment_method  VARCHAR(12) NOT NULL CHECK (payment_method IN ('CASH', 'CARD', 'TRANSFER')),
    received_amount NUMERIC(25, 2),
    change_amount   NUMERIC(25, 2),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT sales_business_id_id_uniq UNIQUE (business_id, id),
    CONSTRAINT sales_business_folio_uniq UNIQUE (business_id, folio_number),
    CONSTRAINT sales_idempotency_uniq UNIQUE (business_id, seller_id, idempotency_key),
    CONSTRAINT sales_seller_same_business_fk
        FOREIGN KEY (business_id, seller_id) REFERENCES users (business_id, id) ON DELETE RESTRICT,
    CONSTRAINT sales_payment_amounts_chk CHECK (
        (payment_method = 'CASH'
            AND received_amount IS NOT NULL AND change_amount IS NOT NULL
            AND received_amount <> 'NaN'::numeric
            AND received_amount >= total AND change_amount = received_amount - total)
        OR (payment_method IN ('CARD', 'TRANSFER')
            AND received_amount IS NULL AND change_amount IS NULL)
    )
);

CREATE INDEX sales_business_history_idx ON sales (business_id, created_at DESC, id DESC);
CREATE INDEX sales_seller_history_idx ON sales (business_id, seller_id, created_at DESC, id DESC);

-- Una partida solo puede enlazar un movimiento del mismo producto y empresa.
ALTER TABLE stock_movements
    ADD CONSTRAINT stock_movements_business_product_id_uniq UNIQUE (business_id, product_id, id);

CREATE TABLE sale_items (
    business_id UUID NOT NULL,
    sale_id     UUID NOT NULL,
    product_id  UUID NOT NULL,
    sku         VARCHAR(60) NOT NULL CHECK (length(btrim(sku)) > 0),
    name        VARCHAR(180) NOT NULL CHECK (length(btrim(name)) > 0),
    unit        VARCHAR(10) NOT NULL CHECK (unit IN ('PZA', 'CAJA', 'KG', 'M', 'L')),
    quantity    NUMERIC(14, 3) NOT NULL CHECK (quantity > 0 AND quantity <> 'NaN'::numeric),
    unit_price  NUMERIC(12, 2) NOT NULL CHECK (unit_price >= 0 AND unit_price <> 'NaN'::numeric),
    line_total  NUMERIC(25, 2) NOT NULL CHECK (line_total = round(unit_price * quantity, 2)),
    movement_id UUID NOT NULL UNIQUE,
    PRIMARY KEY (business_id, sale_id, product_id),
    CONSTRAINT sale_items_sale_same_business_fk
        FOREIGN KEY (business_id, sale_id) REFERENCES sales (business_id, id) ON DELETE RESTRICT,
    CONSTRAINT sale_items_movement_same_product_fk
        FOREIGN KEY (business_id, product_id, movement_id)
        REFERENCES stock_movements (business_id, product_id, id) ON DELETE RESTRICT,
    CONSTRAINT sale_items_whole_units_chk CHECK (unit NOT IN ('PZA', 'CAJA') OR quantity = trunc(quantity))
);

COMMIT;
