import express from "express";
import { requireRoles } from "../../core/auth/session.js";
import { sendError } from "../../core/http/errors.js";
import { createJsonBody } from "../../core/http/json.js";
import { createModuleWrite, requireEnabledModule } from "../../core/modules/access.js";
import { inventoryModuleKey, salesModuleKey } from "../../core/modules/catalog.js";
import { requireBusinessScope } from "../../core/security/business-scope.js";
import { respondToAuthorizedWrite } from "../../core/security/write-response.js";
import { StockError } from "../inventory/movements/stock.js";
import { confirmSale, SaleError } from "./checkout.js";
import { saleInput } from "./input.js";

export function createSalesRouter({ requireSession, authorizedWrite, businessModules, products, movements, sales }) {
  const router = express.Router({ mergeParams: true });
  const writeSale = createModuleWrite(authorizedWrite, businessModules, inventoryModuleKey, salesModuleKey);

  router.post(
    "/",
    requireSession,
    requireRoles("ADMIN", "EMPLOYEE"),
    requireBusinessScope,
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
          confirmSale(client, { products, movements, sales, businessId, sellerId: authUser.id, input })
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
