# Desarrollo Modular

Repositorio para una plataforma modular orientada a pequeños comercios. El primer módulo es Inventario Comercial 1.0.

## Estructura

- `backend/database/`: esquema PostgreSQL, datos de demostración y pruebas de integridad de T02.
- `backend/src/`: servidor Express, configuración y acceso compartido a PostgreSQL.
- `mobile/`: aplicación Flutter de Inventario Comercial para web, con proyecto Android.
- `docs/`: documentación del proyecto.

## Arranque web local con Supabase

Con Flutter en el `PATH`, Node.js 22.21 o posterior y el perfil privado
`backend/.env.supabase` configurado, ejecuta este comando desde la raíz del
repositorio. Compila Flutter y arranca Express en tu computadora con la base
de Supabase.

```bash
bash scripts/start-web.sh
```

En el primer arranque usa `bash scripts/start-web.sh --setup` para instalar las
dependencias del backend. El esquema compartido ya está migrado. Las
migraciones de otros proyectos o versiones se ejecutan explícitamente.

Abre [la aplicación](http://127.0.0.1:3000). Express sirve Flutter y la API
desde la misma dirección. Para publicar este modo web, usa HTTPS en el
dominio público y conserva la API bajo ese mismo origen.

La [guía B17](docs/tasks/backend/B17.md#4-arranque-reproducible) explica cómo
preparar el perfil y arrancar desde PowerShell. Si la compilación ya existe,
ejecuta `npm run start:web` desde `backend/` para servirla.

## Instalación del backend

Desde `backend/`, instala las dependencias con `npm ci` y prepara
`.env.supabase` a partir de `.env.example`. Configura la `DATABASE_URL` de
Supabase con TLS y una clave `JWT_SECRET`. Los comandos de arranque y
administración toman la dirección de la base directamente de ese perfil.

Para inicializar un proyecto Supabase nuevo, ejecuta `npm run migrate` y crea
su primer administrador con `npm run bootstrap:admin` según la guía B03.
`npm start` arranca solo la API. [Guía de instalación B12](docs/tasks/backend/B12.md)

`GET /health` comprueba Express y `GET /health/db` comprueba PostgreSQL.
Para probar la API, consulta [B03](docs/tasks/backend/B03.md) y
[B06](docs/tasks/backend/B06.md).

## Pruebas

Ejecuta `npm test` desde `backend/`. Para las pruebas HTTP contra PostgreSQL real
y las de migraciones, configura `INTEGRATION_DATABASE_URL` con una base aislada
para pruebas y ejecuta
`npm run test:integration`. [Suite de integración B11](docs/tasks/backend/B11.md)
