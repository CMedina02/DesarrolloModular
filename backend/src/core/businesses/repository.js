const businessColumns = "id, name, is_active, created_at, updated_at, time_zone";

export function createBusinesses(pool) {
  return {
    async list({ limit, offset }) {
      const result = await pool.query(
        `SELECT ${businessColumns} FROM businesses ORDER BY id LIMIT $1 OFFSET $2`,
        [limit, offset]
      );
      return result.rows;
    },

    async findById(id) {
      const result = await pool.query(
        `SELECT ${businessColumns} FROM businesses WHERE id = $1`,
        [id]
      );
      return result.rows[0];
    },

    async create(client, { name, isActive = true, timeZone = "America/Merida" }) {
      const result = await client.query(
        `INSERT INTO businesses (name, is_active, time_zone) VALUES ($1, $2, $3)
         RETURNING ${businessColumns}`,
        [name, isActive, timeZone]
      );
      return result.rows[0];
    },

    async update(client, id, { name, isActive, timeZone }) {
      const result = await client.query(
        `UPDATE businesses SET name = COALESCE($2, name),
           is_active = COALESCE($3, is_active), time_zone = COALESCE($4, time_zone), updated_at = now()
         WHERE id = $1 RETURNING ${businessColumns}`,
        [id, name, isActive, timeZone]
      );
      return result.rows[0];
    },
  };
}
