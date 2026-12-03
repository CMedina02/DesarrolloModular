import { sendError } from "../http/errors.js";

export const viewInventory = "view_inventory";
export const registerMovements = "register_movements";
export const confirmSales = "confirm_sales";
export const employeeAccessKeys = Object.freeze([viewInventory, registerMovements, confirmSales]);

export function hasAnyEmployeeAccess(user, keys) {
  if (user.role !== "EMPLOYEE") return true;
  return keys.some((key) => user.employee_access?.includes(key));
}

export function employeeAccessDenied(response) {
  return sendError(response, 403, "EMPLOYEE_ACCESS_DENIED", "Tu cuenta no tiene acceso a esta operación.");
}

export function requireEmployeeAccess(...keys) {
  return (request, response, next) => hasAnyEmployeeAccess(request.authUser, keys)
    ? next()
    : employeeAccessDenied(response);
}
