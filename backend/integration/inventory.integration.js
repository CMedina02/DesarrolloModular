import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { startIntegration } from "./harness.js";

const businessesPath = "/api/v1/businesses";

async function provisionCompany(api, platform, suffix) {
  const { data: business } = await api.call("POST", businessesPath, {
    token: platform, body: { name: `Comercio ${suffix}` }, status: 201,
  });
  const path = `${businessesPath}/${business.id}`;
  const users = {};
  for (const role of ["ADMIN", "EMPLOYEE"]) {
    const email = `${role.toLowerCase()}-${suffix}@example.invalid`;
    const { data: user } = await api.call("POST", path + "/users", {
      token: platform, body: { name: `Cuenta ${role} ${suffix}`, role, email, password: api.password }, status: 201,
    });
    const session = await api.login(email);
    assert.equal(session.user.id, user.id);
    assert.equal(session.user.business_id, business.id);
    assert.equal(session.user.role, role);
    users[role] = { id: user.id, token: session.access_token };
  }

  const { data: modules } = await api.call("GET", path + "/modules", { token: users.ADMIN.token });
  assert.deepEqual(modules, [{ key: "inventory", enabled: false }]);
  await api.call("PUT", path + "/modules/inventory", { token: platform, body: { enabled: true } });
  const inventory = path + "/inventory";
  const { data: category } = await api.call("POST", inventory + "/categories", {
    token: users.ADMIN.token, body: { name: "Herramientas" }, status: 201,
  });
  return { id: business.id, path, inventory, categoryId: category.id, ...users };
}

async function newProduct(api, company, sku) {
  const { data: product } = await api.call("POST", company.inventory + "/products", {
    token: company.ADMIN.token,
    body: { category_id: company.categoryId, sku, name: sku, unit: "KG", sale_price: "19.90" },
    status: 201,
  });
  assert.equal(product.stock_quantity, "0.000");
  assert.equal(product.sale_price, "19.90");
  return product;
}

function move(api, company, product, token, body, status = 201) {
  return api.call("POST", company.inventory + "/movements", {
    token,
    body: { product_id: product.id, ...body },
    status,
  });
}

function checkout(api, company, { key = randomUUID(), token, body, status = 201 }) {
  return api.call("POST", company.path + "/sales", {
    token, body, status, headers: { "Idempotency-Key": key },
  });
}

function cart(items, expectedTotal, payment = { method: "CARD" }) {
  return {
    items: items.map(([product, quantity]) => ({ product_id: product.id, quantity })),
    expected_total: expectedTotal,
    payment,
  };
}

async function checkBalance(api, company, product, expected, movementCount) {
  const { data: current } = await api.call("GET", company.inventory + "/products/" + product.id, {
    token: company.ADMIN.token,
  });
  const query = new URLSearchParams({ product_id: product.id });
  const { data: history } = await api.call("GET", company.inventory + "/movements?" + query, {
    token: company.ADMIN.token,
  });
  assert.equal(current.stock_quantity, expected);
  assert.equal(history.items.length, movementCount);
  assert.equal(history.items[0]?.stock_after ?? "0.000", expected);
  return history.items;
}

test("B18 · Búsqueda completa, zona horaria y cambios de contraseña", { timeout: 90_000 }, async (t) => {
  const api = await startIntegration(t, process.env.INTEGRATION_DATABASE_URL);
  const platform = (await api.login(api.email)).access_token;
  const a = await provisionCompany(api, platform, "mejoras-a");
  const b = await provisionCompany(api, platform, "mejoras-b");

  await t.test("la búsqueda encuentra productos fuera de la primera página sin mezclar empresas ni visibilidad", async () => {
    await api.pool.query(
      `INSERT INTO products (id, business_id, category_id, sku, name, unit)
       SELECT ('10000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
          $1, $2, 'SKU-' || n, 'Producto ' || n, 'PZA'
       FROM generate_series(1, 101) n`, [a.id, a.categoryId]
    );
    await newProduct(api, b, "SKU-101");
    const productsPath = a.inventory + "/products";
    const token = a.EMPLOYEE.token;
    const { data: firstPage } = await api.call("GET", `${productsPath}?limit=100`, { token });
    assert.equal(firstPage.items.length, 100);
    assert(!firstPage.items.some(({ sku }) => sku === "SKU-101"));
    for (const search of ["sku-101", " producto 101 "]) {
      const { data } = await api.call("GET", `${productsPath}?search=${encodeURIComponent(search)}`, { token });
      assert.deepEqual(data.items.map(({ sku, business_id }) => [sku, business_id]), [["SKU-101", a.id]]);
    }
    const { data: literal } = await api.call("GET", `${productsPath}?search=%25`, { token });
    assert.deepEqual(literal.items, []);
    const { data: page } = await api.call("GET", `${productsPath}?search=sku&limit=2&offset=2`, { token });
    assert.deepEqual(page.items.map(({ sku }) => sku), ["SKU-3", "SKU-4"]);
    await api.pool.query("UPDATE products SET is_active = false WHERE business_id = $1 AND sku = 'SKU-101'", [a.id]);
    const { data: hidden } = await api.call("GET", `${productsPath}?search=sku-101`, { token });
    assert.deepEqual(hidden.items, []);
    await api.call("GET", `${productsPath}?search=a&search=b`, { token, status: 400 });
  });

  await t.test("la zona horaria pertenece a la empresa y se entrega en el perfil", async () => {
    const update = (timeZone, token, status) => api.call("PATCH", a.path, {
      token, body: { time_zone: timeZone }, status,
    });
    await update("America/Tijuana", a.ADMIN.token, 403);
    await update("America/Invalida", platform, 400);
    assert.equal((await update("America/Tijuana", platform, 200)).data.time_zone, "America/Tijuana");
    const currentProfile = (token) => api.call("GET", "/api/v1/auth/me", { token });
    const { data: profile } = await currentProfile(a.ADMIN.token);
    assert.equal(profile.business_time_zone, "America/Tijuana");
    assert.equal(profile.business_name, "Comercio mejoras-a");
    assert.equal((await currentProfile(b.ADMIN.token)).data.business_time_zone, "America/Merida");
  });

  await t.test("cambiar o restablecer una contraseña revoca su JWT y respeta roles y empresa", async () => {
    const own = "/api/v1/auth/me/password";
    const email = "employee-mejoras-a@example.invalid";
    const login = (password, status = 200) => api.call("POST", "/api/v1/auth/login", {
      body: { email, password }, status,
    });
    const change = (current, status) => api.call("PATCH", own, {
      token: a.EMPLOYEE.token, body: { current_password: current, new_password: "NuevaClave123" }, status,
    });
    assert.equal((await change("Incorrecta", 400)).data.error.code, "INCORRECT_PASSWORD");
    await change(api.password, 204);
    await api.call("GET", "/api/v1/auth/me", { token: a.EMPLOYEE.token, status: 401 });
    await login(api.password, 401);
    const { data: session } = await login("NuevaClave123");
    assert(!Object.hasOwn(session.user, "password_version"));
    assert(!Object.hasOwn(session.user, "password_hash"));

    const reset = (company, id, token, status) => api.call("PATCH", `${company.path}/users/${id}/password`, {
      token, body: { new_password: "Restablecida456" }, status,
    });
    await reset(a, a.EMPLOYEE.id, session.access_token, 403);
    await reset(a, a.EMPLOYEE.id, b.ADMIN.token, 404);
    await reset(a, b.EMPLOYEE.id, a.ADMIN.token, 404);
    await reset(a, a.ADMIN.id, a.ADMIN.token, 404);
    await reset(a, a.EMPLOYEE.id, a.ADMIN.token, 204);
    await api.call("GET", "/api/v1/auth/me", { token: session.access_token, status: 401 });
    await login("NuevaClave123", 401);
    assert.equal((await login("Restablecida456")).data.user.id, a.EMPLOYEE.id);
  });
});

test("B19 · Accesos de empleados por empresa", { timeout: 90_000 }, async (t) => {
  const api = await startIntegration(t, process.env.INTEGRATION_DATABASE_URL);
  const platform = (await api.login(api.email)).access_token;
  const a = await provisionCompany(api, platform, "accesos-a");
  const b = await provisionCompany(api, platform, "accesos-b");
  await api.call("PUT", a.path + "/modules/sales", { token: platform, body: { enabled: true } });

  const token = a.EMPLOYEE.token;
  const profile = async () => (await api.call("GET", "/api/v1/auth/me", { token })).data;
  const edit = (employeeAccess, { actor = a.ADMIN.token, company = a, user = a.EMPLOYEE.id, status = 200 } = {}) =>
    api.call("PATCH", `${company.path}/users/${user}`, { token: actor, body: { employee_access: employeeAccess }, status });
  const byPath = (path, status = 200) => api.call("GET", a.inventory + path, { token, status });
  const denied = (result) => assert.equal(result.data.error.code, "EMPLOYEE_ACCESS_DENIED");

  assert.deepEqual((await profile()).employee_access, ["view_inventory", "register_movements", "confirm_sales"]);
  await edit(["confirm_sales"], { actor: token, status: 403 });
  await edit(["confirm_sales"], { actor: b.ADMIN.token, status: 404 });
  await edit(["confirm_sales"], { user: b.EMPLOYEE.id, status: 404 });
  await edit(["confirm_sales"], { user: a.ADMIN.id, actor: platform, status: 404 });
  await edit(["ADMIN"], { status: 400 });
  await edit(["confirm_sales", "confirm_sales"], { status: 400 });

  const product = await newProduct(api, a, "PERMISOS-001");
  await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "3.000" });
  const sale = (status) => checkout(api, a, { token, body: cart([[product, "1.000"]], "19.90"), status });
  const entry = (status) => move(api, a, product, token, { movement_type: "IN", quantity: "1.000" }, status);

  assert.deepEqual((await edit(["confirm_sales"])).data.employee_access, ["confirm_sales"]);
  assert.deepEqual((await profile()).employee_access, ["confirm_sales"]);
  await byPath("/products");
  await byPath("/products/" + product.id);
  denied(await byPath("/categories", 403));
  denied(await byPath("/categories/" + a.categoryId, 403));
  denied(await entry(403));
  await sale(201);
  await api.call("GET", a.path + "/sales", { token, status: 403 });

  await edit(["register_movements"]);
  await byPath("/products");
  await entry(201);
  denied(await sale(403));
  denied(await byPath("/categories", 403));

  await edit(["view_inventory"]);
  await byPath("/products");
  await byPath("/categories");
  denied(await entry(403));
  denied(await sale(403));

  assert.deepEqual((await edit([])).data.employee_access, []);
  assert.deepEqual((await profile()).employee_access, []);
  denied(await byPath("/products", 403));
  denied(await byPath("/products/" + product.id, 403));
  await checkBalance(api, a, product, "3.000", 3);
});

test("B11 · Integración de Inventario con PostgreSQL", { timeout: 90_000 }, async (t) => {
  const url = process.env.INTEGRATION_DATABASE_URL;
  assert(url, "Configura INTEGRATION_DATABASE_URL con una base PostgreSQL de pruebas. Consulta docs/tasks/backend/B11.md.");
  const api = await startIntegration(t, url);
  await api.call("GET", "/health");
  await api.call("GET", "/health/db");

  const session = await api.login(api.email);
  assert.equal(session.token_type, "Bearer");
  assert.equal(session.expires_in, 900);
  assert.equal(session.user.role, "PLATFORM_ADMIN");
  const platform = session.access_token;
  const a = await provisionCompany(api, platform, "a");
  const b = await provisionCompany(api, platform, "b");

  await t.test("Ventas se activa por empresa y su consulta es compatible con el cliente anterior", async () => {
    const listSales = (company) => api.call("GET", company.path + "/modules?include=sales", {
      token: company.ADMIN.token,
    });
    const inventory = { key: "inventory", enabled: true };
    const sales = { key: "sales", enabled: false };
    assert.deepEqual((await listSales(a)).data, [inventory, sales]);
    await api.call("PUT", a.path + "/modules/sales", {
      token: a.ADMIN.token, body: { enabled: true }, status: 403,
    });
    await api.call("PUT", a.path + "/modules/sales", { token: platform, body: { enabled: true } });
    assert.deepEqual((await listSales(a)).data, [inventory, { ...sales, enabled: true }]);
    assert.deepEqual((await listSales(b)).data, [inventory, sales]);
    assert.deepEqual((await api.call("GET", a.path + "/modules", { token: a.ADMIN.token })).data, [inventory]);
    await api.call("PUT", a.path + "/modules/sales", { token: platform, body: { enabled: false } });
    assert.deepEqual((await listSales(a)).data, [inventory, sales]);
  });

  await t.test("el esquema de Ventas valida idempotencia, importes y vínculos por empresa", async () => {
    const own = await newProduct(api, a, "VENTAS-LOCAL");
    const foreign = await newProduct(api, b, "VENTAS-AJENO");
    await move(api, a, own, a.EMPLOYEE.token, { movement_type: "IN", quantity: "1" });
    const { data: exit } = await move(api, a, own, a.EMPLOYEE.token, {
      movement_type: "OUT", quantity: "0.500", reason: "Venta VTA-000001",
    });

    const insertSale = (businessId, sellerId, folio, key, change) => api.pool.query(
      `INSERT INTO sales (business_id, seller_id, seller_name, folio_number, idempotency_key,
                          request_hash, total, payment_method, received_amount, change_amount)
       VALUES ($1, $2, 'Venta de prueba', $3, $4, repeat('a', 64), 9.95, 'CASH', 10.00, $5)
       RETURNING id`,
      [businessId, sellerId, folio, key, change]
    );
    const key = randomUUID();
    await assert.rejects(insertSale(a.id, b.EMPLOYEE.id, 1, key, "0.05"), { code: "23503" });
    await assert.rejects(insertSale(a.id, a.EMPLOYEE.id, 1, key, "0.04"), { code: "23514" });
    const { rows: [sale] } = await insertSale(a.id, a.EMPLOYEE.id, 1, key, "0.05");
    await assert.rejects(insertSale(a.id, a.EMPLOYEE.id, 2, key, "0.05"), { code: "23505" });
    await insertSale(b.id, b.EMPLOYEE.id, 1, key, "0.05");

    const insertItem = (businessId, productId, total) => api.pool.query(
      `INSERT INTO sale_items (business_id, sale_id, product_id, sku, name, unit,
                               quantity, unit_price, line_total, movement_id)
       VALUES ($1, $2, $3, 'VENTAS-LOCAL', 'Producto vendido', 'KG', 0.500, 19.90, $4, $5)`,
      [businessId, sale.id, productId, total, exit.id]
    );
    await assert.rejects(insertItem(b.id, foreign.id, "9.95"), { code: "23503" });
    await assert.rejects(insertItem(a.id, foreign.id, "9.95"), { code: "23503" });
    await assert.rejects(insertItem(a.id, own.id, "9.94"), { code: "23514" });
    await insertItem(a.id, own.id, "9.95");
    await assert.rejects(insertItem(a.id, own.id, "9.95"), { code: "23505" });
  });

  await t.test("flujo de catálogo, entrada, salida, ajuste e historial", async () => {
    const { data: profile } = await api.call("GET", "/api/v1/auth/me", { token: a.ADMIN.token });
    assert.equal(profile.business_id, a.id);
    assert(!Object.hasOwn(profile, "password_hash"));
    const product = await newProduct(api, a, "FLUJO");
    const { data: entry } = await move(api, a, product, a.EMPLOYEE.token, {
      movement_type: "IN", quantity: "2.500",
    });
    assert.equal(entry.user_id, a.EMPLOYEE.id);
    const { data: exit } = await move(api, a, product, a.EMPLOYEE.token, {
      movement_type: "OUT", quantity: "0.750", reason: "Venta",
    });
    const { data: adjustment } = await move(api, a, product, a.ADMIN.token, {
      movement_type: "ADJUSTMENT", counted_quantity: "1.500", reason: "Conteo",
    });
    assert.equal(adjustment.user_id, a.ADMIN.id);
    assert.deepEqual([entry, exit, adjustment].map((row) => [row.stock_before, row.quantity_delta, row.stock_after]), [
      ["0.000", "2.500", "2.500"],
      ["2.500", "-0.750", "1.750"],
      ["1.750", "-0.250", "1.500"],
    ]);
    assert.deepEqual(await checkBalance(api, a, product, "1.500", 3), [adjustment, exit, entry]);
  });

  await t.test("roles, aislamiento de empresas y desactivación de módulos", async () => {
    const own = await newProduct(api, a, "COMUN");
    const foreign = await newProduct(api, b, "comun");
    const activate = (enabled) => api.call("PUT", a.path + "/modules/inventory", {
      token: platform, body: { enabled },
    });

    await api.call("GET", a.inventory + "/products", { status: 401 });
    await api.call("GET", a.inventory + "/products", { token: platform, status: 403 });
    await api.call("GET", a.inventory + "/movements", { token: a.EMPLOYEE.token, status: 403 });
    await move(api, a, own, a.EMPLOYEE.token, {
      movement_type: "ADJUSTMENT", counted_quantity: "1", reason: "Conteo",
    }, 403);
    await api.call("GET", b.inventory + "/products", {
      token: a.ADMIN.token, headers: { "x-business-id": b.id }, status: 404,
    });
    await api.call("GET", a.inventory + "/products/" + foreign.id, { token: a.ADMIN.token, status: 404 });
    await move(api, a, foreign, a.ADMIN.token, { movement_type: "IN", quantity: "1" }, 404);
    const { data: foreignHistory } = await api.call("GET", a.inventory + "/movements?" +
      new URLSearchParams({ product_id: foreign.id }), { token: a.ADMIN.token });
    assert.deepEqual(foreignHistory.items, []);
    await api.call("PUT", a.path + "/modules/inventory", {
      token: a.ADMIN.token, body: { enabled: false }, status: 403,
    });

    await move(api, a, own, a.ADMIN.token, { movement_type: "IN", quantity: "2" });
    await activate(false);
    try {
      await api.call("GET", a.inventory + "/products", { token: a.ADMIN.token, status: 403 });
      await move(api, a, own, a.ADMIN.token, { movement_type: "IN", quantity: "1" }, 403);
      await api.call("GET", b.inventory + "/products", { token: b.EMPLOYEE.token });
    } finally {
      await activate(true);
    }
    await checkBalance(api, a, own, "2.000", 1);
    await checkBalance(api, b, foreign, "0.000", 0);
  });

  await t.test("dos salidas concurrentes mantienen el saldo y registran un solo movimiento de salida", async () => {
    const product = await newProduct(api, a, "CONCURRENCIA");
    await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "1.200" });
    const exits = await Promise.all([a.ADMIN.token, a.EMPLOYEE.token].map((token) =>
      move(api, a, product, token, { movement_type: "OUT", quantity: "0.800", reason: "Pedido" }, null)
    ));
    assert.deepEqual(exits.map(({ status }) => status).sort(), [201, 409]);
    assert.equal(exits.find(({ status }) => status === 409).data.error.code, "CONFLICT");
    const history = await checkBalance(api, a, product, "0.400", 2);
    assert.equal(history.filter((row) => row.movement_type === "OUT").length, 1);
  });

  await t.test("un fallo al registrar el historial revierte el stock y el historial sigue inmutable", async () => {
    const product = await newProduct(api, a, "REVERSION");
    const { data: original } = await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "1" });
    await api.pool.query(`
      CREATE FUNCTION b11_reject_test_movement() RETURNS TRIGGER AS $$
      BEGIN
        IF NEW.reason = 'B11 rollback' THEN
          RAISE EXCEPTION 'Fallo simulado del historial B11';
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
      CREATE TRIGGER b11_reject_test_movement BEFORE INSERT ON stock_movements
        FOR EACH ROW EXECUTE FUNCTION b11_reject_test_movement();
    `);

    const { data: error } = await move(api, a, product, a.ADMIN.token, {
      movement_type: "IN", quantity: "2", reason: "B11 rollback",
    }, 500);
    assert.equal(error.error.code, "INTERNAL_ERROR");
    assert.deepEqual(await checkBalance(api, a, product, "1.000", 1), [original]);
    await assert.rejects(api.pool.query("DELETE FROM stock_movements WHERE id = $1", [original.id]), /inmutables/);
  });

  await t.test("revocar el rol durante una escritura impide que la mutación se confirme", async () => {
    const product = await newProduct(api, a, "REVOCACION");
    const blocker = await api.pool.connect();
    let pending;
    try {
      const { rows: [{ pid }] } = await blocker.query("SELECT pg_backend_pid() AS pid");
      await blocker.query("BEGIN");
      await blocker.query("UPDATE users SET role = 'EMPLOYEE' WHERE id = $1", [a.ADMIN.id]);
      pending = api.call("PATCH", a.inventory + "/products/" + product.id, {
        token: a.ADMIN.token, body: { name: "Cambio sin permiso" }, status: 403,
      });
      pending.catch(() => {});
      let waiting = false;
      for (let attempt = 0; attempt < 100; attempt++) {
        const blocked = await api.pool.query(
          "SELECT 1 FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)) AND query LIKE '%FOR SHARE%'",
          [pid]
        );
        if (blocked.rowCount > 0) {
          waiting = true;
          break;
        }
        await delay(25);
      }
      assert(waiting, "La escritura debe esperar a que termine el cambio de rol.");
      await blocker.query("COMMIT");
      assert.equal((await pending).data.error.code, "FORBIDDEN");
      const { data: unchanged } = await api.call("GET", a.inventory + "/products/" + product.id, {
        token: a.ADMIN.token,
      });
      assert.equal(unchanged.name, "REVOCACION");
    } finally {
      try {
        await blocker.query("ROLLBACK");
      } finally {
        if (pending) await pending.catch(() => {});
        blocker.release();
      }
    }
  });
});

test("B15 · Confirmación de Ventas con PostgreSQL", { timeout: 90_000 }, async (t) => {
  const api = await startIntegration(t, process.env.INTEGRATION_DATABASE_URL);
  const { access_token: platform } = await api.login(api.email);
  const a = await provisionCompany(api, platform, "ventas-a");
  const b = await provisionCompany(api, platform, "ventas-b");
  const setModule = (key, enabled) => api.call("PUT", a.path + "/modules/" + key, {
    token: platform, body: { enabled },
  });

  await t.test("valida acceso, carrito y módulos antes de registrar la venta", async () => {
    const own = await newProduct(api, a, "CAJA-LOCAL");
    const foreign = await newProduct(api, b, "CAJA-AJENO");
    const body = cart([[own, "1"]], "19.90");
    const token = a.EMPLOYEE.token;
    await checkout(api, a, { body, status: 401 });
    await checkout(api, a, { body, token: platform, status: 403 });
    await checkout(api, b, { body, token, status: 404 });
    await checkout(api, a, { body, token, status: 403 });
    await setModule("sales", true);
    await setModule("inventory", false);
    await checkout(api, a, { body, token, status: 403 });
    await setModule("inventory", true);
    await checkout(api, a, { body, token, key: "no-es-un-uuid", status: 400 });
    await checkout(api, a, { body: cart([[own, "1"], [own, "1"]], "39.80"), token, status: 400 });
    await checkout(api, a, { body: cart([[foreign, "1"]], "19.90"), token, status: 404 });
    await checkout(api, a, { body: { ...body, ignored: "x".repeat(5000) }, token, status: 400 });
    await checkout(api, a, { body: { ...body, ignored: "x".repeat(8500) }, token, status: 413 });
    const { rows: [count] } = await api.pool.query("SELECT count(*)::int AS sales FROM sales");
    assert.equal(count.sales, 0);
  });

  await t.test("confirma las partidas redondeadas y reintenta con el mismo folio", async () => {
    const first = await newProduct(api, a, "REDONDEO-1");
    const second = await newProduct(api, a, "REDONDEO-2");
    for (const product of [first, second]) {
      await api.call("PATCH", a.inventory + "/products/" + product.id, {
        token: a.ADMIN.token, body: { sale_price: "19.99" },
      });
      await move(api, a, product, a.EMPLOYEE.token, { movement_type: "IN", quantity: "1" });
    }

    const token = a.EMPLOYEE.token;
    const key = randomUUID();
    const body = cart([[first, "0.5"], [second, "0.500"]], "20.00", { method: "CASH", received_amount: "21.00" });
    const outcomes = await Promise.all([1, 2].map(() => checkout(api, a, { token, key, body, status: null })));
    assert.deepEqual(outcomes.map(({ status }) => status).sort(), [200, 201]);
    const { data: receipt } = outcomes.find(({ status }) => status === 201);
    assert.deepEqual(outcomes.find(({ status }) => status === 200).data, receipt);
    assert.equal(receipt.folio, "VTA-000001");
    assert.equal(receipt.seller_id, a.EMPLOYEE.id);
    assert.equal(receipt.total, "20.00");
    assert.deepEqual(receipt.payment, { method: "CASH", received_amount: "21.00", change_amount: "1.00" });
    assert.deepEqual(receipt.items.map(({ line_total }) => line_total), ["10.00", "10.00"]);

    for (const product of [first, second]) {
      const [movement] = await checkBalance(api, a, product, "0.500", 2);
      assert.equal(movement.id, receipt.items.find(({ product_id }) => product_id === product.id).movement_id);
      assert.equal(movement.reason, "Venta VTA-000001");
      assert.equal(movement.user_id, a.EMPLOYEE.id);
    }
    await api.call("PATCH", a.inventory + "/products/" + first.id, {
      token: a.ADMIN.token, body: { sale_price: "89.90", name: "Nombre nuevo", is_active: false },
    });
    const retryBody = cart([[second, "0.5"], [{ id: first.id.toUpperCase() }, "0.500"]], "20.00", body.payment);
    assert.deepEqual((await checkout(api, a, { token, key, body: retryBody, status: 200 })).data, receipt);
    const changed = await checkout(api, a, { token, key, body: { ...body, expected_total: "20.01" }, status: 409 });
    assert.equal(changed.data.error.code, "IDEMPOTENCY_CONFLICT");
    await setModule("sales", false);
    await checkout(api, a, { token, key, body, status: 403 });
    await setModule("sales", true);
  });

  await t.test("conserva el carrito y el stock ante falta de unidades o cambio de total", async () => {
    const product = await newProduct(api, a, "DISPONIBLE");
    const empty = await newProduct(api, a, "SIN-UNIDADES");
    await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "2" });
    const token = a.ADMIN.token;
    const key = randomUUID();
    const insufficient = await checkout(api, a, { token, key, body: cart([[product, "1"], [empty, "1"]], "39.80"), status: 409 });
    assert.equal(insufficient.data.error.code, "INSUFFICIENT_STOCK");
    const price = await checkout(api, a, { token, key, body: cart([[product, "1"]], "18.00"), status: 409 });
    assert.equal(price.data.error.code, "SALE_TOTAL_CHANGED");
    await checkout(api, a, { token, key, body: cart([[product, "1"]], "19.90", { method: "CASH", received_amount: "19.00" }), status: 400 });
    await checkBalance(api, a, product, "2.000", 1);
    await checkBalance(api, a, empty, "0.000", 0);
    const { data: receipt } = await checkout(api, a, { token, key, body: cart([[product, "1"]], "19.90") });
    assert.equal(receipt.folio, "VTA-000002");
    assert.deepEqual(receipt.payment, { method: "CARD" });
  });

  await t.test("dos cajas no pueden confirmar la misma última unidad", async () => {
    const product = await newProduct(api, a, "ULTIMA-UNIDAD");
    await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "1" });
    const body = cart([[product, "1"]], "19.90", { method: "TRANSFER" });
    const results = await Promise.all([a.ADMIN.token, a.EMPLOYEE.token].map((token) =>
      checkout(api, a, { token, body, status: null })
    ));
    assert.deepEqual(results.map(({ status }) => status).sort(), [201, 409]);
    assert.equal(results.find(({ status }) => status === 409).data.error.code, "INSUFFICIENT_STOCK");
    const [exit] = await checkBalance(api, a, product, "0.000", 2);
    assert.equal(exit.id, results.find(({ status }) => status === 201).data.items[0].movement_id);
  });

  await t.test("un error posterior a los movimientos revierte venta, saldos y folio", async () => {
    const product = await newProduct(api, a, "VENTA-REVERSA");
    await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "1" });
    await api.pool.query(`
      CREATE FUNCTION b15_reject_item() RETURNS TRIGGER AS $$
      BEGIN
        RAISE EXCEPTION 'Fallo simulado de partida B15';
      END;
      $$ LANGUAGE plpgsql;
      CREATE TRIGGER b15_reject_item BEFORE INSERT ON sale_items
        FOR EACH ROW EXECUTE FUNCTION b15_reject_item();
    `);
    const token = a.ADMIN.token;
    const key = randomUUID();
    const body = cart([[product, "1"]], "19.90");
    try {
      const failure = await checkout(api, a, { token, key, body, status: 500 });
      assert.equal(failure.data.error.code, "INTERNAL_ERROR");
      await checkBalance(api, a, product, "1.000", 1);
      const { rows: [state] } = await api.pool.query(
        `SELECT last_number, EXISTS (SELECT 1 FROM sales WHERE idempotency_key = $2) AS saved
         FROM sales_folio_counters WHERE business_id = $1`, [a.id, key]
      );
      assert.deepEqual(state, { last_number: "3", saved: false });
    } finally {
      await api.pool.query("DROP TRIGGER b15_reject_item ON sale_items");
    }
    const { data: receipt } = await checkout(api, a, { token, key, body });
    assert.equal(receipt.folio, "VTA-000004");
    await checkBalance(api, a, product, "0.000", 2);
  });
});

test("B16 · Historial y detalle de Ventas con PostgreSQL", { timeout: 90_000 }, async (t) => {
  const api = await startIntegration(t, process.env.INTEGRATION_DATABASE_URL);
  const { access_token: platform } = await api.login(api.email);
  const a = await provisionCompany(api, platform, "historial-a");
  const b = await provisionCompany(api, platform, "historial-b");
  const setModule = (company, key, enabled) => api.call("PUT", company.path + "/modules/" + key, {
    token: platform, body: { enabled },
  });
  for (const company of [a, b]) await setModule(company, "sales", true);
  const product = await newProduct(api, a, "HISTORIAL-PROPIO");
  const foreignProduct = await newProduct(api, b, "HISTORIAL-AJENO");
  await move(api, a, product, a.ADMIN.token, { movement_type: "IN", quantity: "3" });
  await move(api, b, foreignProduct, b.ADMIN.token, { movement_type: "IN", quantity: "1" });

  const { data: first } = await checkout(api, a, {
    token: a.EMPLOYEE.token,
    body: cart([[product, "1"]], "19.90", { method: "CASH", received_amount: "20.00" }),
  });
  const { data: second } = await checkout(api, a, {
    token: a.ADMIN.token, body: cart([[product, "1"]], "19.90"),
  });
  const { data: third } = await checkout(api, a, {
    token: a.EMPLOYEE.token, body: cart([[product, "1"]], "19.90", { method: "TRANSFER" }),
  });
  const { data: foreign } = await checkout(api, b, {
    token: b.EMPLOYEE.token, body: cart([[foreignProduct, "1"]], "19.90"),
  });
  const firstTime = "2026-12-02T16:30:00.000001Z";
  const laterTime = "2026-12-02T16:30:00.000002Z";
  await api.pool.query(
    `UPDATE sales SET created_at = CASE WHEN id = $1 THEN $2::timestamptz ELSE $3::timestamptz END
     WHERE business_id = $4`, [first.id, firstTime, laterTime, a.id]
  );
  const list = (query = {}) => api.call("GET", a.path + "/sales?" + new URLSearchParams(query), {
    token: a.ADMIN.token,
  });
  const detail = (id, status = 200) => api.call("GET", a.path + "/sales/" + id, {
    token: a.ADMIN.token, status,
  });

  await t.test("lista, ordena, pagina y filtra solo ventas de la empresa", async () => {
    const order = [second.id, third.id].sort().reverse().concat(first.id);
    const { data: page } = await list({ limit: "2" });
    assert.equal(page.limit, 2);
    assert.equal(page.offset, 0);
    assert.deepEqual(page.items.map(({ id }) => id), order.slice(0, 2));
    assert(page.items.every((row) => !Object.hasOwn(row, "items") && !Object.hasOwn(row, "request_hash")));
    assert.deepEqual((await list({ limit: "2", offset: "2" })).data.items.map(({ id }) => id), [first.id]);
    assert.deepEqual((await list({ seller_id: a.EMPLOYEE.id })).data.items.map(({ id }) => id), [third.id, first.id]);
    assert.deepEqual((await list({ seller_id: b.EMPLOYEE.id })).data.items, []);
    assert.deepEqual((await list({ folio: foreign.folio })).data.items.map(({ id }) => id), [first.id]);
    assert.deepEqual((await list({ folio: "VTA-999999" })).data.items, []);
    assert.deepEqual((await list({ to: laterTime })).data.items.map(({ id }) => id), [first.id]);
    assert.deepEqual((await list({ from: laterTime })).data.items.map(({ id }) => id), order.slice(0, 2));
    const { data: filtered } = await list({
      from: "2026-12-02T10:30:00.000001-06:00", to: laterTime, seller_id: a.EMPLOYEE.id, folio: first.folio,
    });
    assert.deepEqual(filtered.items.map(({ id }) => id), [first.id]);
    assert.equal(filtered.items[0].created_at, firstTime);
  });

  await t.test("el detalle conserva los datos de la venta cuando cambian el producto y el vendedor", async () => {
    await api.call("PATCH", a.inventory + "/products/" + product.id, {
      token: a.ADMIN.token, body: { sku: "HISTORIAL-NUEVO", name: "Nombre nuevo", sale_price: "31.00", is_active: false },
    });
    await api.call("PATCH", a.path + "/users/" + a.EMPLOYEE.id, {
      token: platform, body: { name: "Vendedor actualizado" },
    });
    const { data } = await detail(first.id);
    assert.deepEqual(data, { ...first, created_at: firstTime });
    assert.deepEqual(data.payment, { method: "CASH", received_amount: "20.00", change_amount: "0.10" });
  });

  await t.test("valida filtros, permisos, ámbito y módulos de lectura", async () => {
    for (const query of [
      "limit=0", "offset=9007199254740992", "seller_id=invalido", "folio=VTA-1",
      "folio=VTA-9223372036854775808", "from=2026-02-30T00:00:00Z",
      new URLSearchParams({ from: laterTime, to: laterTime }),
      "folio=VTA-000001&folio=VTA-000002",
    ]) {
      await api.call("GET", a.path + "/sales?" + query, { token: a.ADMIN.token, status: 400 });
    }
    await detail("invalido", 400);
    await detail(foreign.id, 404);
    await detail(randomUUID(), 404);
    for (const path of [a.path + "/sales", a.path + "/sales/" + first.id]) {
      await api.call("GET", path, { status: 401 });
      await api.call("GET", path, { token: a.EMPLOYEE.token, status: 403 });
      await api.call("GET", path, { token: platform, status: 403 });
      await api.call("GET", path, { token: b.ADMIN.token, status: 404 });
    }
    await setModule(a, "inventory", false);
    await list();
    await detail(first.id);
    await setModule(a, "sales", false);
    await api.call("GET", a.path + "/sales", { token: a.ADMIN.token, status: 403 });
    await detail(first.id, 403);
    await api.call("GET", b.path + "/sales/" + foreign.id, { token: b.ADMIN.token });
  });
});
