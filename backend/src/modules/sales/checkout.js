import { createHash } from "node:crypto";
import { calculateStock, StockError } from "../inventory/movements/stock.js";
import { quantityToMillis } from "../inventory/quantity.js";

export class SaleError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

function cents(amount) {
  return BigInt(amount.replace(".", ""));
}

function formatCents(amount) {
  const digits = amount.toString().padStart(3, "0");
  return `${digits.slice(0, -2)}.${digits.slice(-2)}`;
}

function prepareItem(product, quantity) {
  if (!product.is_active) {
    throw new SaleError(409, "PRODUCT_INACTIVE", `El producto ${product.sku} está inactivo.`);
  }

  let stock;
  try {
    stock = calculateStock(product, { type: "OUT", quantity });
  } catch (error) {
    if (error instanceof StockError && error.status === 409) {
      throw new SaleError(409, "INSUFFICIENT_STOCK", `El producto ${product.sku} no tiene existencias suficientes.`);
    }
    throw error;
  }

  const lineCents = (cents(product.sale_price) * quantityToMillis(quantity) + 500n) / 1000n;
  return {
    stock, lineCents,
    item: {
      product_id: product.id, sku: product.sku, name: product.name, unit: product.unit,
      quantity, unit_price: product.sale_price, line_total: formatCents(lineCents),
    },
  };
}

function confirmPayment(payment, total) {
  if (payment.method !== "CASH") return payment;
  const received = cents(payment.received_amount);
  if (received < total) {
    throw new SaleError(400, "VALIDATION_ERROR", "El efectivo recibido debe cubrir el total de la venta.");
  }
  return { ...payment, change_amount: formatCents(received - total) };
}

export function saleSummary(row) {
  const payment = { method: row.payment_method };
  if (row.payment_method === "CASH") {
    payment.received_amount = row.received_amount;
    payment.change_amount = row.change_amount;
  }
  return {
    id: row.id,
    business_id: row.business_id,
    folio: "VTA-" + String(row.folio_number).padStart(6, "0"),
    seller_id: row.seller_id,
    seller_name: row.seller_name,
    created_at: row.created_at,
    currency: row.currency,
    total: row.total,
    payment,
  };
}

export async function confirmSale(client, { products, movements, sales, businessId, sellerId, input }) {
  const { key, items, expectedTotal, payment } = input;
  const hash = createHash("sha256").update(JSON.stringify({ items, expectedTotal, payment })).digest("hex");
  await sales.lockConfirmation(client, businessId, sellerId, key);
  const existing = await sales.findConfirmation(client, businessId, sellerId, key);
  if (existing) {
    if (existing.request_hash !== hash) {
      throw new SaleError(409, "IDEMPOTENCY_CONFLICT", "Esta clave ya identifica una venta con otros datos.");
    }
    const savedItems = await sales.listItems(client, businessId, existing.id);
    return { sale: { ...saleSummary(existing), items: savedItems }, replayed: true };
  }

  const catalog = await products.lockManyForUpdate(client, businessId, items.map((item) => item.product_id));
  if (catalog.length !== items.length) return undefined;

  const quantities = new Map(items.map(({ product_id, quantity }) => [product_id, quantity]));
  const prepared = catalog.map((product) => prepareItem(product, quantities.get(product.id)));
  const total = prepared.reduce((sum, entry) => sum + entry.lineCents, 0n);
  if (formatCents(total) !== expectedTotal) {
    throw new SaleError(409, "SALE_TOTAL_CHANGED", "El total cambió. Actualiza los precios antes de confirmar.");
  }

  const row = await sales.create(client, {
    businessId, sellerId, key, hash, total: expectedTotal, payment: confirmPayment(payment, total),
  });
  const summary = saleSummary(row);
  const savedItems = [];
  for (const { item, stock } of prepared) {
    const productId = item.product_id;
    await products.setStock(client, businessId, productId, stock.after);
    const movement = await movements.create(client, {
      businessId, productId, userId: sellerId, type: "OUT", reason: `Venta ${summary.folio}`, ...stock,
    });
    savedItems.push({ ...item, movement_id: movement.id });
  }
  await sales.insertItems(client, businessId, row.id, savedItems);
  return { sale: { ...summary, items: savedItems }, replayed: false };
}
