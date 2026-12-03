import { readFileSync } from "node:fs";
import { parseEnv } from "node:util";
import { readDatabaseUrl } from "../src/core/config.js";

const profilePath = new URL("../.env.supabase", import.meta.url);

function loadProfile() {
  let profile;
  try {
    profile = parseEnv(readFileSync(profilePath, "utf8"));
  } catch {
    throw new Error("No se pudo leer backend/.env.supabase. Consulta la guía B17.");
  }

  const databaseUrl = readDatabaseUrl(profile);
  const { hostname } = new URL(databaseUrl);
  if (!/^(?:db\.[a-z0-9]+\.supabase\.co|[a-z0-9-]+\.pooler\.supabase\.com)$/i.test(hostname)) {
    throw new Error("DATABASE_URL en backend/.env.supabase debe apuntar a PostgreSQL en Supabase.");
  }

  process.env.DATABASE_URL = databaseUrl;
  for (const name of ["HOST", "PORT", "JWT_SECRET"]) {
    if (profile[name] !== undefined) process.env[name] ??= profile[name];
  }
}

try {
  loadProfile();
} catch (error) {
  console.error(error.message);
  process.exit(1);
}
