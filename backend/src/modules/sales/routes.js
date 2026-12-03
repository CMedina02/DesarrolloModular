import express from "express";
import { requireRoles } from "../../core/auth/session.js";
import { notFound, sendError } from "../../core/http/errors.js";
import { createJsonBody } from "../../core/http/json.js";
import { pagination } from "../../core/http/pagination.js";
import { createModuleWrite, requireEnabledModule } from "../../core/modules/access.js";
import { inventoryModuleKey, salesModuleKey } from "../../core/modules/catalog.js";
import { requireBusinessScope } from "../../core/security/business-scope.js";
import { confirmSales, requireEmployeeAccess } from "../../core/security/employee-access.js";
import { respondToAuthorizedWrite } from "../../core/security/write-response.js";
import { isUuid } from "../../core/validation.js";
import { StockError } from "../inventory/movements/stock.js";
import { confirmSale, SaleError, saleSummary } from "./checkout.js";
import { saleFilters, saleInput } from "./input.js";

export function createSalesRouter({ requireSession, authorizedWrite, businessModules, products, movements, sales }) {
  const router = express.Router({ mergeParams: true });
  const writeSale = createModuleWrite(authorizedWrite, businessModules, inventoryModuleKey, salesModuleKey);
  const readSales = [requireSession, requireRoles("ADMIN"), requireBusinessScope,
    requireEnabledModule(businessModules, salesModuleKey)];

  router.get("/", readSales, async (request, response) => {
    const page = pagination(request.query);
    const filters = saleFilters(request.query);
    if (!page || !filters) {
      return sendError(response, 400, "VALIDATION_ERROR", "Revisa la paginación y los filtros de ventas.");
    }

    const rows = await sales.list(request.businessId, { ...page, ...filters });
    return response.json({ items: rows.map(saleSummary), ...page });
  });

  router.get("/:saleId", readSales, async (request, response) => {
    const { saleId } = request.params;
    if (!isUuid(saleId)) {
      return sendError(response, 400, "VALIDATION_ERROR", "El identificador de venta debe ser un UUID.");
    }

    const sale = await sales.findById(request.businessId, saleId);
    return sale ? response.json({ ...saleSummary(sale), items: sale.items }) : notFound(response);
  });

  router.post(
    "/",
    requireSession,
    requireRoles("ADMIN", "EMPLOYEE"),
    requireBusinessScope,
    requireEmployeeAccess(confirmSales),
    requireEnabledModule(businessModules, salesModuleKey),
    requireEnabledModule(businessModules, inventoryModuleKey),
    createJsonBody("8kb"),
    async (request, response) => {
      const input = saleInput(request.get("Idempotency-Key"), request.body);
      if (!input) {
        return sendError(response, 400, "VALIDATION_ERROR", "Revisa la clave de confirmación, el carrito, el total y el pago.");
      }

      const { authUser, businessId } = request;
      try {
        const outcome = await writeSale(authUser, businessId, (client) =>
          confirmSale(client, { products, movements, sales, businessId, sellerId: authUser.id, input }),
          confirmSales
        );
        const result = outcome.resource;
        return respondToAuthorizedWrite(response, result?.replayed ? 200 : 201, { ...outcome, resource: result?.sale });
      } catch (error) {
        if (error instanceof SaleError || error instanceof StockError) {
          return sendError(response, error.status, error.code, error.message);
        }
        throw error;
      }
    },
  );

  return router;
}
