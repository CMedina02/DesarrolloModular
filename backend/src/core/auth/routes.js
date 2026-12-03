import express from "express";
import { rateLimit } from "express-rate-limit";
import { sendError } from "../http/errors.js";
import { jsonBody } from "../http/json.js";
import { normalizeEmail } from "./input.js";
import { hashPassword, isValidPassword, minimumNewPasswordLength, verifyPassword } from "./password.js";
import { unauthorized } from "./session.js";

export function createAuthRouter({ users, tokens }, requireSession) {
  const router = express.Router();
  const limitCredentials = () => rateLimit({
    limit: 10,
    windowMs: 60_000,
    standardHeaders: "draft-8",
    legacyHeaders: false,
    handler: (_request, response) =>
      sendError(response, 429, "TOO_MANY_REQUESTS", "Demasiados intentos. Vuelve a intentarlo más tarde."),
  });

  router.use((_request, response, next) => {
    response.set("Cache-Control", "no-store");
    next();
  });

  router.post("/login", limitCredentials(), jsonBody, async (request, response) => {
    const { email: inputEmail, password, ...unexpected } = request.body ?? {};
    const email = normalizeEmail(inputEmail);
    if (!email || !isValidPassword(password) || Object.keys(unexpected).length > 0) {
      return sendError(response, 400, "VALIDATION_ERROR", "Revisa el correo y la contraseña.");
    }

    const user = await users.findByEmail(email);
    const valid = await verifyPassword(password, user?.password_hash);
    if (!user || !valid) {
      return unauthorized(response);
    }

    const { password_hash: _passwordHash, password_version: passwordVersion, ...profile } = user;
    return response.json({
      access_token: await tokens.issue(user.id, passwordVersion),
      token_type: "Bearer",
      expires_in: tokens.expiresIn,
      user: profile,
    });
  });

  router.get("/me", requireSession, (request, response) => response.json(request.authUser));

  router.patch("/me/password", requireSession, limitCredentials(), jsonBody, async (request, response) => {
    const { current_password: current, new_password: next, ...unexpected } = request.body ?? {};
    if (!isValidPassword(current) || !isValidPassword(next, minimumNewPasswordLength) ||
        current === next || Object.keys(unexpected).length > 0) {
      return sendError(response, 400, "VALIDATION_ERROR", "Elige una contraseña nueva de 8 a 256 caracteres.");
    }

    const user = await users.findByEmail(request.authUser.email);
    if (user?.id !== request.authUser.id || !(await verifyPassword(current, user.password_hash))) {
      return sendError(response, 400, "INCORRECT_PASSWORD", "La contraseña actual es incorrecta.");
    }

    if (!(await users.replacePassword(user.id, user.password_hash, await hashPassword(next)))) {
      return sendError(response, 409, "CONFLICT", "La cuenta cambió durante la operación. Inicia sesión de nuevo.");
    }
    return response.status(204).end();
  });

  return router;
}
