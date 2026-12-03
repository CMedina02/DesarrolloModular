import { employeeAccessKeys } from "../security/employee-access.js";

export const userProfileColumns = `
  u.id, u.business_id, u.name, u.email, u.role, u.is_active, u.created_at, u.updated_at, u.employee_access
`;

export function createBusinessUsers(pool) {
  return {
    async list(businessId, mayManageAdmins, { limit, offset }) {
      const result = await pool.query(
        `SELECT ${userProfileColumns}
         FROM users AS u
         WHERE u.business_id = $1 AND ($2::boolean OR u.role = 'EMPLOYEE')
         ORDER BY u.id LIMIT $3 OFFSET $4`,
        [businessId, mayManageAdmins, limit, offset]
      );
      return result.rows;
    },

    async create(client, businessId, { name, email, passwordHash, role, isActive = true, employeeAccess = employeeAccessKeys }) {
      const result = await client.query(
        `INSERT INTO users AS u (business_id, name, email, password_hash, role, is_active, employee_access)
         VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING ${userProfileColumns}`,
        [businessId, name, email, passwordHash, role, isActive, employeeAccess]
      );
      return result.rows[0];
    },

    async update(client, businessId, userId, mayManageAdmins, { name, email, role, isActive, employeeAccess }) {
      const result = await client.query(
        `UPDATE users AS u SET name = COALESCE($3, u.name),
           email = COALESCE($4, u.email), role = COALESCE($5, u.role),
           is_active = COALESCE($6, u.is_active), employee_access = COALESCE($8, u.employee_access), updated_at = now()
         WHERE u.business_id = $1 AND u.id = $2
           AND ($7::boolean OR u.role = 'EMPLOYEE')
           AND ($8::text[] IS NULL OR COALESCE($5, u.role) = 'EMPLOYEE')
         RETURNING ${userProfileColumns}`,
        [businessId, userId, name, email, role, isActive, mayManageAdmins, employeeAccess]
      );
      return result.rows[0];
    },

    async resetEmployeePassword(client, businessId, userId, passwordHash) {
      const result = await client.query(
        `UPDATE users SET password_hash = $3, password_version = password_version + 1, updated_at = now()
         WHERE business_id = $1 AND id = $2 AND role = 'EMPLOYEE'`,
        [businessId, userId, passwordHash]
      );
      return result.rowCount === 1;
    },
  };
}
