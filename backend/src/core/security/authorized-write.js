import { withTransaction } from "../database/transaction.js";
import { hasAnyEmployeeAccess } from "./employee-access.js";

export function createAuthorizedWrite(pool) {
  return (session, operation, employeeAccess) => withTransaction(pool, async (client) => {
    const { rows: [actor] } = await client.query(
      "SELECT business_id, role, is_active, employee_access FROM users WHERE id = $1 FOR SHARE",
      [session.id]
    );
    if (!actor?.is_active) {
      return { status: "unauthenticated" };
    }

    if (actor.business_id !== session.business_id) {
      return { status: "out_of_scope" };
    }
    if (actor.business_id !== null) {
      const { rows: [business] } = await client.query(
        "SELECT is_active FROM businesses WHERE id = $1 FOR SHARE",
        [actor.business_id]
      );
      if (!business?.is_active) {
        return { status: "unauthenticated" };
      }
    }

    if (actor.role !== session.role) {
      return { status: "forbidden" };
    }
    if (employeeAccess && !hasAnyEmployeeAccess(actor, [employeeAccess])) {
      return { status: "employee_access_denied" };
    }

    return { status: "authorized", resource: await operation(client) };
  });
}
