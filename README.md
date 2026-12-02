# Desarrollo Modular

Repositorio para una plataforma modular orientada a pequeños comercios. El primer módulo es Inventario Comercial 1.0.

## Estructura

- `backend/database/`: esquema PostgreSQL, datos de demostración y pruebas de integridad de T02.
- `backend/src/`: servidor Express, configuración y acceso compartido a PostgreSQL.
- `mobile/`: aplicación Flutter de Inventario Comercial para web, con proyecto Android.
- `docs/`: documentación del proyecto.

## Arranque web local

Con Flutter en el `PATH`, PostgreSQL en ejecución y el backend configurado,
ejecuta este comando desde la raíz del repositorio. Compila el cliente y
arranca Express en modo web.

```bash
bash scripts/start-web.sh
```

Para la primera instalación con una base vacía, crea la base y prepara
`backend/.env` según la guía de instalación. Después ejecuta
`bash scripts/start-web.sh --setup` para instalar las dependencias del backend,
aplicar las migraciones y arrancar la web. Crea el primer administrador desde
otra terminal siguiendo la guía B03.

Abre [la aplicación](http://127.0.0.1:3000). Express sirve Flutter y la API
desde la misma dirección. Para publicar este modo web, usa HTTPS en el
dominio público y conserva la API bajo ese mismo origen.

## Web local con PostgreSQL en Supabase

Express puede usar el perfil privado `backend/.env.supabase` para conectarse
a Supabase mientras Flutter Web se ejecuta en el navegador local. La
[guía B17](docs/tasks/backend/B17.md) explica el arranque desde Linux o Windows
y cómo verificar Ventas contra la base compartida.

## Instalación del backend

Requiere Node.js 22.21 o posterior y una base PostgreSQL. Desde `backend/`,
instala las dependencias con `npm ci` y prepara `.env` a partir de
`.env.example`. Configura `DATABASE_URL` y una clave `JWT_SECRET`.

En una base vacía, ejecuta `npm run migrate`. Si ya instalaste T02 con los
scripts oficiales, consulta el procedimiento de adopción antes de migrar.
Después puedes inicializar el administrador con `npm run bootstrap:admin` según
la guía y arrancar con `npm start`. [Guía de instalación B12](docs/tasks/backend/B12.md)

`GET /health` comprueba Express y `GET /health/db` comprueba PostgreSQL.
Para probar la API, consulta [B03](docs/tasks/backend/B03.md) y
[B06](docs/tasks/backend/B06.md).

## Pruebas

Ejecuta `npm test` desde `backend/`. Para las pruebas HTTP contra PostgreSQL real
y las de migraciones, configura `INTEGRATION_DATABASE_URL` y ejecuta
`npm run test:integration`. [Suite de integración B11](docs/tasks/backend/B11.md)
