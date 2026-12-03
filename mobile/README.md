# Inventario Comercial 1.0 — Cliente Flutter (`mobile/`)

Aplicación cliente en **Flutter, Dart y Riverpod** para **DesarrolloModular** (Core + módulo Inventario Comercial 1.0).

## Estructura del proyecto

```text
lib/
  main.dart                          # Monta ProviderScope y la app raíz
  app/                               # MaterialApp, enrutador y tema Material 3
  core/
    config/                          # AppConfig (--dart-define) y provider
    models/                          # Modelos Dart alineados con OpenAPI 3.1.0
    network/                         # ApiClient (/api/v1 y /health) y traducción de errores
  features/
    auth/                            # Login, /auth/me, token seguro (900 s), AuthGate
    shell/                           # Navegación por rol (PLATFORM_ADMIN, ADMIN, EMPLOYEE)
    admin/                           # Empresas, usuarios y activación de módulos (Core)
    categories/                      # Listado paginado, acceso al catálogo y CRUD de categorías
    products/                        # Catálogo, esqueleto de carga, filtros y CRUD
    movements/                       # Entradas, salidas, ajustes e historial (ADMIN)
    sales/                           # Nueva venta POS (F13) e historial/detalle (F14)
    home/                            # Vista de configuración pública de entorno
  core/
    widgets/                         # Componentes compartidos Material 3 (F11–F12)
test/                                # Pruebas unitarias, de widgets y flujo E2E (F01–F14)
```

## Requisitos locales

- Flutter SDK `3.47.4` (Dart `3.13.3`) en `PATH`.
- **Web:** navegador compatible con Flutter Web.
- **Windows escritorio (`-d windows`):** requiere Visual Studio con la carga de trabajo **Desktop development with C++**.
- **Android:** requiere Android SDK (`cmdline-tools`) y licencias aceptadas (`flutter doctor --android-licenses`).

## Verificación automatizada (reproducible)

Desde `mobile/`:

```bash
flutter pub get
flutter analyze
flutter test
flutter build web --no-web-resources-cdn
```

## Arranque contra backend real

### Web

Sigue el [arranque web local con Supabase](../README.md#arranque-web-local-con-supabase). Si
`API_BASE_URL` se omite, Flutter Web usa el origen de la página. El modo web
de Express sirve la compilación y la API en ese mismo origen.

Para los flujos con roles, configura el perfil según la [guía B17](../docs/tasks/backend/B17.md).
Crea cuentas de prueba para `PLATFORM_ADMIN`, `ADMIN` y `EMPLOYEE`, y activa
Inventario para la empresa de prueba.

En **Nueva venta**, el buscador consulta el catálogo completo por nombre o SKU
y el carrito conserva las partidas al buscar o cambiar de página. En **Ventas**,
el filtro **Hasta** incluye el día seleccionado y el historial usa la zona
horaria configurada en **Empresas** por el administrador de plataforma. La zona
inicial es `America/Merida`.

Cada usuario puede cambiar su contraseña en **Perfil**. Los administradores
pueden restablecer las de empleados desde **Empleados** o **Usuarios**, según
su rol. El cambio invalida las sesiones anteriores de la cuenta.

En **Empleados → Editar empleado → Accesos**, el administrador puede habilitar
**Consultar inventario**, **Registrar movimientos** y **Realizar ventas** por
cuenta. Los módulos de la empresa también deben estar activos. El servidor
aplica el cambio al guardar y el menú de una sesión abierta se actualiza en la
siguiente comprobación del perfil, cada 30 segundos mientras la app esté activa.

En la lista de empleados puedes revisar sus accesos y usar el menú de cada fila
para editar la cuenta o restablecer su contraseña. En **Categorías**, tocar una
fila abre **Catálogo** con esa categoría seleccionada. Usa **Todas** para quitar
el filtro.

### Clientes nativos

Selecciona el dispositivo con `flutter devices`. El emulador Android usa
`10.0.2.2` para conectarse al host de desarrollo. Para un teléfono físico,
usa una URL HTTPS de la API accesible desde el dispositivo.

```bash
# Windows escritorio
flutter run -d windows --dart-define=API_BASE_URL=http://127.0.0.1:3000 --dart-define=APP_ENV=development

# Emulador Android (apuntando al host local)
flutter run -d android --dart-define=API_BASE_URL=http://10.0.2.2:3000 --dart-define=APP_ENV=development
```

> **Seguridad:** `--dart-define` solo debe incluir configuración pública (URL y entorno). Nunca incluyas credenciales, contraseñas ni tokens en archivos versionados ni en comandos guardados.

## Lista de comprobación manual E2E (F09)

1. **Instalación:** `flutter pub get`, `flutter analyze`, `flutter test` y arranque en el objetivo elegido.
2. **Flujo `ADMIN`:** login → crear categoría → crear producto (`19.90`, stock `0.000`) → entrada → salida → ajuste → consultar historial.
3. **Flujo `EMPLOYEE`:** login → consultar productos activos → registrar entrada/salida → confirmar ausencia de edición, ajuste, empleados e historial.
4. **Aislamiento:** cerrar sesión e ingresar con cuenta de segunda empresa; verificar catálogos y saldos separados y limpieza del estado anterior.
5. **Recuperación:** credenciales inválidas (`401`), sesión vencida (900 s), módulo Inventario deshabilitado (`enabled: false`), pérdida de conexión (confirmación incierta + verificar saldo), stock insuficiente (`409`) y listas vacías.

## Lista de validación completa en Windows (F15)

1. **Verificación automatizada y compilación web** (desde `mobile/`):
   - `flutter analyze` (sin errores ni advertencias).
   - `flutter test` (incluyendo F01–F14: tema 60-20-10, navegación responsiva, `NewSaleScreen` y `SalesHistoryScreen`).
   - `flutter build web --no-web-resources-cdn --no-wasm-dry-run`.
2. **Arranque integrado con Supabase:** desde `backend/`, ejecutar `npm.cmd run start:web` en PowerShell y verificar `GET /health` y `GET /health/db` en `http://127.0.0.1:3000`. El perfil privado y el certificado se preparan según [B17](../docs/tasks/backend/B17.md).
3. **Roles y activación de módulos:**
   - `PLATFORM_ADMIN`: confirmar que **Módulos** muestra `inventory` y `sales` independientes; activar ambos para la empresa demo.
   - `ADMIN`: revisar rediseño 60-20-10 en escritorio y móvil web (`390 px`, incluyendo hoja **Más**), acceso a **Nueva venta** y **Ventas**.
   - `EMPLOYEE`: confirmar acceso a **Catálogo**, **Nueva venta**, **Categorías**, **Movimientos** y **Perfil**, sin acceso a **Ventas**, **Historial** ni **Empleados**.
4. **Venta coordinada de 2 piezas (evidencia sin credenciales):**
   - Anotar el saldo inicial del producto de prueba en **Catálogo**.
   - En **Nueva venta**, vender **2 piezas** (`PZA`), confirmar y anotar el **folio** (`VTA-......`) y el cambio si fue en efectivo.
   - Abrir el folio en **Ventas** y confirmar partidas, precio histórico, total y método de pago.
   - Volver a **Catálogo** e **Historial** y verificar que el saldo bajó en exactamente `2` y que existe la salida `OUT` con motivo `Venta VTA-......`.

El 2 de diciembre de 2026 se validó el flujo web en Linux con Supabase. Se registró el folio de prueba `VTA-000002` por 2 piezas de `VENTA-F15` y $60.00 MXN, y se verificó la salida `OUT` de 5 a 3 piezas. El comprobante, el catálogo y el carrito se revisaron también a 390 px. La ejecución en Windows queda pendiente.
