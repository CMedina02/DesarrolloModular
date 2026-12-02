const saleColumns = `
  id, business_id, folio_number, seller_id, seller_name, currency, total,
  payment_method, received_amount, change_amount,
  to_char(created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') AS created_at
`;

async function listItems(database, businessId, saleId) {
  const result = await database.query(
    `SELECT product_id, sku, name, unit, quantity, unit_price, line_total, movement_id
     FROM sale_items WHERE business_id = $1 AND sale_id = $2 ORDER BY product_id`,
    [businessId, saleId]
  );
  return result.rows;
}

export function createSales(pool) {
  return {
    async list(businessId, { sellerId, folioNumber, from, to, limit, offset }) {
      const result = await pool.query(
        `SELECT ${saleColumns} FROM sales AS s
         WHERE s.business_id = $1
           AND ($2::uuid IS NULL OR s.seller_id = $2)
           AND ($3::bigint IS NULL OR s.folio_number = $3)
           AND ($4::timestamptz IS NULL OR s.created_at >= $4)
           AND ($5::timestamptz IS NULL OR s.created_at < $5)
         ORDER BY s.created_at DESC, s.id DESC
         LIMIT $6 OFFSET $7`,
        [businessId, sellerId, folioNumber, from, to, limit, offset]
      );
      return result.rows;
    },

    async findById(businessId, saleId) {
      const result = await pool.query(
        `SELECT ${saleColumns} FROM sales WHERE business_id = $1 AND id = $2`,
        [businessId, saleId]
      );
      const sale = result.rows[0];
      if (!sale) return undefined;

      return { ...sale, items: await listItems(pool, businessId, saleId) };
    },

    async lockConfirmation(client, businessId, sellerId, key) {
      const identity = JSON.stringify([businessId, sellerId, key]);
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [identity]);
    },

    async findConfirmation(client, businessId, sellerId, key) {
      const result = await client.query(
        `SELECT ${saleColumns}, request_hash FROM sales
         WHERE business_id = $1 AND seller_id = $2 AND idempotency_key = $3`,
        [businessId, sellerId, key]
      );
      return result.rows[0];
    },

    async create(client, { businessId, sellerId, key, hash, total, payment }) {
      const result = await client.query(
        `WITH folio AS (
           INSERT INTO sales_folio_counters (business_id, last_number) VALUES ($1, 1)
           ON CONFLICT (business_id) DO UPDATE
             SET last_number = sales_folio_counters.last_number + 1
           RETURNING last_number
         )
         INSERT INTO sales (business_id, seller_id, seller_name, folio_number,
                            idempotency_key, request_hash, total, payment_method, received_amount, change_amount)
         SELECT $1, $2, u.name, folio.last_number, $3, $4, $5, $6, $7, $8
         FROM folio CROSS JOIN users AS u WHERE u.business_id = $1 AND u.id = $2
         RETURNING ${saleColumns}`,
        [businessId, sellerId, key, hash, total, payment.method,
          payment.received_amount ?? null, payment.change_amount ?? null]
      );
      return result.rows[0];
    },

    async insertItems(client, businessId, saleId, items) {
      await client.query(
        `INSERT INTO sale_items (business_id, sale_id, product_id, sku, name, unit,
                                 quantity, unit_price, line_total, movement_id)
         SELECT $1, $2, product_id, sku, name, unit, quantity, unit_price, line_total, movement_id
         FROM jsonb_to_recordset($3::jsonb) AS lines(product_id uuid, sku text, name text, unit text,
                                                     quantity numeric, unit_price numeric, line_total numeric, movement_id uuid)`,
        [businessId, saleId, JSON.stringify(items)]
      );
    },

    listItems,
  };
}
