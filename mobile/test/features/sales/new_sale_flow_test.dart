import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:inventario_comercial/app/app.dart';
import 'package:inventario_comercial/core/config/app_config.dart';
import 'package:inventario_comercial/core/config/app_config_provider.dart';
import 'package:inventario_comercial/core/models/sale.dart';
import 'package:inventario_comercial/core/network/api_client_provider.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/auth/data/token_storage.dart';

const _bizId = '22222222-2222-4222-8222-222222222222';
const _catId = '33333333-3333-4333-8333-333333333333';
const _prod1Id = '44444444-4444-4444-8444-444444444441';
const _prod2Id = '44444444-4444-4444-8444-444444444442';
const _userId = '55555555-5555-4555-8555-555555555555';

Map<String, dynamic> _productJson({
  required String id,
  required String sku,
  required String name,
  required String unit,
  required String salePrice,
  required String stockQuantity,
}) {
  return {
    'id': id,
    'business_id': _bizId,
    'category_id': _catId,
    'sku': sku,
    'name': name,
    'unit': unit,
    'cost_price': '50.00',
    'sale_price': salePrice,
    'stock_quantity': stockQuantity,
    'min_stock': '2.000',
    'is_active': true,
    'created_at': '2026-11-20T18:00:00Z',
    'updated_at': '2026-11-20T18:00:00Z',
  };
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final testConfig = AppConfig.fromValues(
    rawApiBaseUrl: 'http://127.0.0.1:3000',
  );

  group('SaleMath exact decimal calculations (B13/B15)', () {
    test('redondea mitades hacia arriba por partida y genera UUIDv4 válido', () {
      // 0.500 kg * $19.99 = $9.995 -> $10.00
      final line = SaleMath.lineTotalCents(
        unitPriceCents: SaleMath.tryParseCents('19.99')!,
        quantityMillis: SaleMath.tryParseQuantityMillis('0.500')!,
      );
      expect(SaleMath.formatCents(line), '10.00');

      final uuid = SaleMath.generateUuidV4();
      expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
            .hasMatch(uuid),
        isTrue,
      );
    });
  });

  group('F13 Nueva venta (POS) UI flows', () {
    Future<void> pumpLoggedInApp(
      WidgetTester tester, {
      required http.Client client,
      Size size = const Size(1280, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(testConfig),
            httpClientProvider.overrideWithValue(client),
            tokenStorageProvider.overrideWithValue(InMemoryTokenStorage()),
          ],
          child: const InventarioComercialApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'admin@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();
    }

    testWidgets('recupera el folio tras perder la respuesta y refresca el catálogo', (
      tester,
    ) async {
      String? receivedKey;
      Map<String, dynamic>? sentBody;
      var checkoutCalls = 0;
      var catalogReads = 0;
      final catalogSearches = <String>[];

      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-admin',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': _userId,
                'business_id': _bizId,
                'name': 'Admin Caja',
                'email': 'admin@demo.local',
                'role': 'ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/modules')) {
          return http.Response(
            jsonEncode([
              {'key': 'inventory', 'enabled': true},
              {'key': 'sales', 'enabled': true},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/products')) {
          if (request.url.queryParameters['limit'] != '100') catalogReads++;
          final search = request.url.queryParameters['search'];
          if (search != null) catalogSearches.add(search);
          return http.Response(
            jsonEncode({
              'items': [
                if (search == 'TOR-001') _productJson(
                  id: _prod1Id,
                  sku: 'TOR-001',
                  name: 'Tornillo Caja',
                  unit: 'PZA',
                  salePrice: checkoutCalls == 0 ? '99.00' : '110.00',
                  stockQuantity: checkoutCalls == 0 ? '10.000' : '8.000',
                ),
                if (search != 'TOR-001') _productJson(
                  id: _prod2Id,
                  sku: 'PIN-001',
                  name: 'Pintura Blanca',
                  unit: 'L',
                  salePrice: '95.00',
                  stockQuantity: '5.000',
                ),
              ],
              'limit': 100,
              'offset': 0,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/sales') && request.method == 'POST') {
          final key = request.headers['Idempotency-Key'];
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          checkoutCalls++;
          if (checkoutCalls == 1) {
            receivedKey = key;
            sentBody = body;
            throw http.ClientException('La venta se guardó, pero se perdió la respuesta');
          }
          expect(key, receivedKey);
          expect(body, sentBody);
          return http.Response(
            jsonEncode({
              'id': '99999999-9999-4999-8999-999999999999',
              'business_id': _bizId,
              'folio': 'VTA-000042',
              'seller_id': _userId,
              'seller_name': 'Admin Caja',
              'created_at': '2026-12-02T18:00:00Z',
              'currency': 'MXN',
              'total': '198.00',
              'payment': {
                'method': 'CASH',
                'received_amount': '200.00',
                'change_amount': '2.00',
              },
              'items': [
                {
                  'product_id': _prod1Id,
                  'sku': 'TOR-001',
                  'name': 'Tornillo Caja',
                  'unit': 'PZA',
                  'quantity': '2.000',
                  'unit_price': '99.00',
                  'line_total': '198.00',
                  'movement_id': '88888888-8888-4888-8888-888888888888',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpLoggedInApp(tester, client: client);
      await tester.tap(find.text('Nueva venta'));
      await tester.pumpAndSettle();

      // The initial page omits the product returned by the API search.
      expect(find.text('Tornillo Caja'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('sale_search_field')),
        'TOR-001',
      );
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();
      expect(catalogSearches, contains('TOR-001'));
      expect(find.text('Tornillo Caja'), findsOneWidget);
      expect(find.text('Pintura Blanca'), findsNothing);

      // Add 2 pieces ($198.00)
      await tester.tap(find.byKey(const Key('sale_add_product_$_prod1Id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_add_product_$_prod1Id')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sale_total_amount')), findsOneWidget);
      expect(find.text('\$198.00'), findsWidgets);

      await tester.enterText(find.byKey(const Key('sale_search_field')), 'PIN-001');
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();
      expect(catalogSearches, contains('PIN-001'));
      expect(find.text('Pintura Blanca'), findsOneWidget);
      expect(find.text('\$198.00'), findsWidgets);

      // Enter cash $200.00 -> change $2.00
      await tester.enterText(
        find.byKey(const Key('sale_received_amount_field')),
        '200',
      );
      await tester.pumpAndSettle();
      expect(find.text('\$2.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sale_confirm_button')));
      await tester.pumpAndSettle();

      final recovery = find.byKey(const Key('sale_recover_confirmation_button'));
      expect(recovery, findsOneWidget);
      expect(find.byKey(const Key('sale_confirm_button')), findsNothing);
      await tester.tap(find.text('Catálogo').first);
      await tester.pumpAndSettle();
      final readsBeforeRecovery = catalogReads;
      await tester.tap(find.text('Nueva venta').first);
      await tester.pumpAndSettle();
      expect(recovery, findsOneWidget);
      await tester.tap(recovery);
      await tester.pumpAndSettle();

      expect(receivedKey, isNotNull);
      expect(checkoutCalls, 2);
      expect(sentBody?['expected_total'], '198.00');
      expect(find.byKey(const Key('sale_confirmed_card')), findsOneWidget);
      expect(find.text('Folio: VTA-000042'), findsOneWidget);
      await tester.tap(find.text('Catálogo').first);
      await tester.pumpAndSettle();
      expect(catalogReads, greaterThan(readsBeforeRecovery));
    });

    testWidgets('stock insuficiente (409) muestra error y conserva el carrito para corregir', (
      tester,
    ) async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-admin',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': _userId,
                'business_id': _bizId,
                'name': 'Admin Caja',
                'email': 'admin@demo.local',
                'role': 'ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/modules')) {
          return http.Response(
            jsonEncode([
              {'key': 'inventory', 'enabled': true},
              {'key': 'sales', 'enabled': true},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/products')) {
          return http.Response(
            jsonEncode({
              'items': [
                _productJson(
                  id: _prod1Id,
                  sku: 'TOR-001',
                  name: 'Tornillo Caja',
                  unit: 'PZA',
                  salePrice: '99.00',
                  stockQuantity: '5.000',
                ),
              ],
              'limit': 100,
              'offset': 0,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/products/$_prod1Id')) {
          return http.Response(
            jsonEncode(_productJson(
              id: _prod1Id,
              sku: 'TOR-001',
              name: 'Tornillo Caja',
              unit: 'PZA',
              salePrice: '99.00',
              stockQuantity: '0.000',
            )),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/sales') && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'INSUFFICIENT_STOCK',
                'message': 'El producto TOR-001 no tiene existencias suficientes.',
              },
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpLoggedInApp(tester, client: client);
      await tester.tap(find.text('Nueva venta'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sale_add_product_$_prod1Id')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tarjeta'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sale_confirm_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sale_error_banner')), findsOneWidget);
      expect(
        find.text('El producto TOR-001 no tiene existencias suficientes.'),
        findsOneWidget,
      );
      // Cart is preserved so operator can adjust
      expect(find.byKey(const Key('sale_qty_$_prod1Id')), findsOneWidget);
    });

    testWidgets('doble toque durante confirmación pendiente envía una sola solicitud', (
      tester,
    ) async {
      var saleCalls = 0;
      final completer = Completer<http.Response>();

      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-admin',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': _userId,
                'business_id': _bizId,
                'name': 'Admin Caja',
                'email': 'admin@demo.local',
                'role': 'ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/modules')) {
          return http.Response(
            jsonEncode([
              {'key': 'inventory', 'enabled': true},
              {'key': 'sales', 'enabled': true},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/products')) {
          return http.Response(
            jsonEncode({
              'items': [
                _productJson(
                  id: _prod1Id,
                  sku: 'TOR-001',
                  name: 'Tornillo Caja',
                  unit: 'PZA',
                  salePrice: '50.00',
                  stockQuantity: '5.000',
                ),
              ],
              'limit': 100,
              'offset': 0,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/sales') && request.method == 'POST') {
          saleCalls++;
          return completer.future;
        }
        return http.Response(
          jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpLoggedInApp(tester, client: client);
      await tester.tap(find.text('Nueva venta'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sale_add_product_$_prod1Id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tarjeta'));
      await tester.pumpAndSettle();

      final confirmBtn = find.byKey(const Key('sale_confirm_button'));
      await tester.tap(confirmBtn);
      await tester.pump();
      await tester.tap(confirmBtn, warnIfMissed: false);
      await tester.pump();

      expect(saleCalls, 1);

      completer.complete(
        http.Response(
          jsonEncode({
            'id': '99999999-9999-4999-8999-999999999998',
            'business_id': _bizId,
            'folio': 'VTA-000043',
            'seller_id': _userId,
            'seller_name': 'Admin Caja',
            'created_at': '2026-12-02T18:00:00Z',
            'currency': 'MXN',
            'total': '50.00',
            'payment': {'method': 'CARD'},
            'items': [
              {
                'product_id': _prod1Id,
                'sku': 'TOR-001',
                'name': 'Tornillo Caja',
                'unit': 'PZA',
                'quantity': '1.000',
                'unit_price': '50.00',
                'line_total': '50.00',
                'movement_id': '88888888-8888-4888-8888-888888888887',
              },
            ],
          }),
          201,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Folio: VTA-000043'), findsOneWidget);
    });

    testWidgets('vista móvil (390px) abre carrito desde la barra inferior y confirma venta', (
      tester,
    ) async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-admin',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': _userId,
                'business_id': _bizId,
                'name': 'Admin Caja',
                'email': 'admin@demo.local',
                'role': 'ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/modules')) {
          return http.Response(
            jsonEncode([
              {'key': 'inventory', 'enabled': true},
              {'key': 'sales', 'enabled': true},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/products')) {
          return http.Response(
            jsonEncode({
              'items': [
                _productJson(
                  id: _prod1Id,
                  sku: 'TOR-001',
                  name: 'Tornillo Caja',
                  unit: 'PZA',
                  salePrice: '25.00',
                  stockQuantity: '10.000',
                ),
              ],
              'limit': 100,
              'offset': 0,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/sales') && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': '99999999-9999-4999-8999-999999999997',
              'business_id': _bizId,
              'folio': 'VTA-000044',
              'seller_id': _userId,
              'seller_name': 'Admin Caja',
              'created_at': '2026-12-02T18:00:00Z',
              'currency': 'MXN',
              'total': '25.00',
              'payment': {'method': 'TRANSFER'},
              'items': [
                {
                  'product_id': _prod1Id,
                  'sku': 'TOR-001',
                  'name': 'Tornillo Caja',
                  'unit': 'PZA',
                  'quantity': '1.000',
                  'unit_price': '25.00',
                  'line_total': '25.00',
                  'movement_id': '88888888-8888-4888-8888-888888888886',
                },
              ],
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpLoggedInApp(
        tester,
        client: client,
        size: const Size(390, 844),
      );
      await tester.tap(find.text('Nueva venta'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sale_add_product_$_prod1Id')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sale_mobile_cart_bar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sale_mobile_cart_bar')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Transf.'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_confirm_button')));
      await tester.pumpAndSettle();

      expect(find.text('Folio: VTA-000044'), findsOneWidget);
    });
  });
}
