import { isUuid } from "../../core/validation.js";
import { formatQuantityMillis, normalizeQuantity, quantityToMillis } from "../inventory/quantity.js";

const amountFormat = /^(0|[1-9][0-9]{0,22})\.[0-9]{2}$/;

function isAmount(value) {
  return typeof value === "string" && value === value.trim() && amountFormat.test(value);
}

function hasFields(value, fields) {
  return value !== null && typeof value === "object" && !Array.isArray(value) &&
    Object.keys(value).length === fields.length && fields.every((field) => Object.hasOwn(value, field));
}

function paymentInput(payment) {
  if (payment?.method === "CASH") {
    return hasFields(payment, ["method", "received_amount"]) && isAmount(payment.received_amount)
      ? { method: "CASH", received_amount: payment.received_amount }
      : null;
  }

  return hasFields(payment, ["method"]) && ["CARD", "TRANSFER"].includes(payment.method)
    ? { method: payment.method }
    : null;
}

export function saleInput(key, body) {
  if (!isUuid(key) || !hasFields(body, ["items", "expected_total", "payment"]) ||
      !isAmount(body.expected_total) || !Array.isArray(body.items) ||
      body.items.length < 1 || body.items.length > 50) {
    return null;
  }

  const payment = paymentInput(body.payment);
  if (!payment) return null;

  const quantities = new Map();
  for (const item of body.items) {
    if (!hasFields(item, ["product_id", "quantity"]) || !isUuid(item.product_id)) return null;
    const productId = item.product_id.toLowerCase();
    const quantity = normalizeQuantity(item.quantity);
    if (!quantity || quantities.has(productId)) return null;
    const millis = quantityToMillis(quantity);
    if (millis === 0n) return null;
    quantities.set(productId, formatQuantityMillis(millis));
  }

  const items = [...quantities.keys()].sort().map((productId) => ({
    product_id: productId, quantity: quantities.get(productId),
  }));
  return { key: key.toLowerCase(), items, expectedTotal: body.expected_total, payment };
}
