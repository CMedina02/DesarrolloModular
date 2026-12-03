import { normalizeEmail } from "../auth/input.js";
import { isValidPassword, minimumNewPasswordLength } from "../auth/password.js";
import { employeeAccessKeys } from "../security/employee-access.js";
import { normalizeName } from "../validation.js";

const businessFields = ["name", "is_active", "time_zone"];
const userFields = ["name", "email", "role", "is_active", "employee_access"];
const userCreateFields = [...userFields, "password"];

function hasAllowedFields(body, allowed) {
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return false;
  }

  const keys = Object.keys(body);
  return keys.length > 0 && keys.every((key) => allowed.includes(key));
}

export function businessInput(body, creating) {
  if (!hasAllowedFields(body, businessFields)) {
    return null;
  }

  const { name: rawName, is_active: isActive, time_zone: rawTimeZone } = body;
  const name = normalizeName(rawName, 160);
  const timeZone = normalizeTimeZone(rawTimeZone);
  if (((creating || rawName !== undefined) && !name) ||
      (isActive !== undefined && typeof isActive !== "boolean") ||
      (rawTimeZone !== undefined && !timeZone)) {
    return null;
  }

  return { name, isActive, ...(timeZone && { timeZone }) };
}

function normalizeTimeZone(raw) {
  const value = normalizeName(raw, 100);
  if (!value || (!/^UTC$/i.test(value) && !/^[A-Za-z_+-]+(?:\/[A-Za-z0-9_+-]+)+$/.test(value))) return null;
  try {
    return new Intl.DateTimeFormat("es-MX", { timeZone: value }).resolvedOptions().timeZone;
  } catch {
    return null;
  }
}

export function userInput(body, creating) {
  if (!hasAllowedFields(body, creating ? userCreateFields : userFields)) {
    return null;
  }

  const { name: rawName, email: rawEmail, role, password, is_active: isActive, employee_access: employeeAccess } = body;
  const name = normalizeName(rawName, 150);
  const email = normalizeEmail(rawEmail);
  if (((creating || rawName !== undefined) && !name) ||
      ((creating || rawEmail !== undefined) && !email) ||
      ((creating || role !== undefined) && !["ADMIN", "EMPLOYEE"].includes(role)) ||
      (creating && !isValidPassword(password, minimumNewPasswordLength)) ||
      (employeeAccess !== undefined && (role === "ADMIN" || !Array.isArray(employeeAccess) ||
        employeeAccess.length > employeeAccessKeys.length || new Set(employeeAccess).size !== employeeAccess.length ||
        !employeeAccess.every((key) => employeeAccessKeys.includes(key)))) ||
      (isActive !== undefined && typeof isActive !== "boolean")) {
    return null;
  }

  return { name, email, role, password, isActive, ...(employeeAccess !== undefined && { employeeAccess }) };
}
