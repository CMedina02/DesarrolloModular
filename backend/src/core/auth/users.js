import { userProfileColumns } from "../users/repository.js";

const activeUsers = `
  FROM users AS u
  LEFT JOIN businesses AS b ON b.id = u.business_id
  WHERE u.is_active
    AND (u.business_id IS NULL OR b.is_active)
`;

export function createAuthUsers(pool) {
  return {
    async findByEmail(email) {
      const result = await pool.query(
        `SELECT ${userProfileColumns}, u.password_hash, u.password_version,
           b.name AS business_name, b.time_zone AS business_time_zone ${activeUsers} AND lower(u.email) = lower($1)`,
        [email]
      );
      return result.rows[0];
    },

    async findById(id) {
      const result = await pool.query(
        `SELECT ${userProfileColumns}, u.password_version,
           b.name AS business_name, b.time_zone AS business_time_zone ${activeUsers} AND u.id = $1`,
        [id]
      );
      return result.rows[0];
    },

    async replacePassword(id, currentHash, nextHash) {
      const result = await pool.query(
        `UPDATE users AS u SET password_hash = $3, password_version = password_version + 1,
           updated_at = now()
         WHERE u.id = $1 AND u.password_hash = $2 AND u.is_active
           AND (u.business_id IS NULL OR EXISTS (
             SELECT 1 FROM businesses AS b WHERE b.id = u.business_id AND b.is_active
           ))`,
        [id, currentHash, nextHash]
      );
      return result.rowCount === 1;
    },
  };
}
