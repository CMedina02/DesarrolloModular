import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:inventario_comercial/app/app.dart';
import 'package:inventario_comercial/core/config/app_config.dart';
import 'package:inventario_comercial/core/config/app_config_provider.dart';
import 'package:inventario_comercial/core/network/api_client_provider.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/auth/data/token_storage.dart';

const _bizId = '22222222-2222-4222-8222-222222222222';
const _adminId = '55555555-5555-4555-8555-555555555551';
const _empId = '55555555-5555-4555-8555-555555555552';
const _sale1Id = '77777777-7777-4777-8777-777777777771';
const _prod1Id = '44444444-4444-4444-8444-444444444441';

Map<String, dynamic> _saleSummaryJson({
  required String id,
  required String folio,
  String sellerId = _adminId,
  String sellerName = 'Admin Caja',
  String total = '198.00',
  String method = 'CASH',
  String? receivedAmount = '200.00',
  String? changeAmount = '2.00',
}) {
  return {
    'id': id,
    'business_id': _bizId,
    'folio': folio,
    'seller_id': sellerId,
    'seller_name': sellerName,
    'created_at': '2026-12-02T18:00:00Z',
    'currency': 'MXN',
    'total': total,
    'payment': {
      'method': method,
      if (method == 'CASH') ...{
        'received_amount': receivedAmount,
        'change_amount': changeAmount,
      },
    },
  };
}

void main() {
  final testConfig = AppConfig.fromValues(
    rawApiBaseUrl: 'http://127.0.0.1:3000',
  );

  Future<void> pumpLoggedInApp(
    WidgetTester tester, {
    required http.Client client,
    String email = 'admin@demo.local',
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

    await tester.enterText(find.byKey(const Key('login_email_field')), email);
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'password-123456789',
    );
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();
  }

  group('F14 Historial y detalle de venta', () {
    testWidgets(
      'abre detalle desde folio y conserva precio histórico aunque cambie el catálogo',
      (tester) async {
        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-admin',
                'token_type': 'Bearer',
                'expires_in': 900,
                'user': {
                  'id': _adminId,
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
            // Even with inventory disabled, ADMIN can inspect sales history.
            return http.Response(
              jsonEncode([
                {'key': 'inventory', 'enabled': false},
                {'key': 'sales', 'enabled': true},
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/users')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': _empId,
                    'business_id': _bizId,
                    'name': 'Cajera Dos',
                    'email': 'emp@demo.local',
                    'role': 'EMPLOYEE',
                    'is_active': true,
                    'created_at': '2026-11-20T18:00:00Z',
                    'updated_at': '2026-11-20T18:00:00Z',
                  },
                ],
                'limit': 25,
                'offset': 0,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/sales')) {
            return http.Response(
              jsonEncode({
                'items': [
                  _saleSummaryJson(id: _sale1Id, folio: 'VTA-000042'),
                ],
                'limit': 25,
                'offset': 0,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/sales/$_sale1Id')) {
            // Historical price $99.00 preserved even if catalog changed later.
            return http.Response(
              jsonEncode({
                ..._saleSummaryJson(id: _sale1Id, folio: 'VTA-000042'),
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
        await tester.tap(find.text('Ventas'));
        await tester.pumpAndSettle();

        final saleRow = find.byKey(const Key('sale_row_VTA-000042'));
        expect(find.descendant(of: saleRow, matching: find.text('VTA-000042')), findsOneWidget);
        expect(find.text('\$198.00 MXN'), findsOneWidget);

        await tester.tap(saleRow);
        await tester.pumpAndSettle();

        expect(find.text('Detalle de venta · VTA-000042'), findsOneWidget);
        expect(find.text('Tornillo Caja'), findsOneWidget);
        expect(
          find.text('SKU: TOR-001 · 2.000 PZA × \$99.00'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sale_detail_total')), findsOneWidget);
        expect(find.text('\$200.00'), findsOneWidget);
        expect(find.text('\$2.00'), findsOneWidget);
      },
    );

    testWidgets(
      'soporta filtros por folio, lista vacía, error con reintento y paginación',
      (tester) async {
        var failNextList = false;

        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-admin',
                'token_type': 'Bearer',
                'expires_in': 900,
                'user': {
                  'id': _adminId,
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
          if (request.url.path.endsWith('/sales')) {
            if (failNextList) {
              failNextList = false;
              return http.Response(
                jsonEncode({
                  'error': {
                    'code': 'INTERNAL_ERROR',
                    'message': 'Error temporal al consultar ventas.',
                  },
                }),
                500,
                headers: {'content-type': 'application/json'},
              );
            }

            final folio = request.url.queryParameters['folio'];
            final offset =
                int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;

            if (folio == 'VTA-000099') {
              return http.Response(
                jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
                200,
                headers: {'content-type': 'application/json'},
              );
            }

            if (offset == 25) {
              return http.Response(
                jsonEncode({
                  'items': [
                    _saleSummaryJson(
                      id: '77777777-7777-4777-8777-777777777726',
                      folio: 'VTA-000026',
                      method: 'CARD',
                    ),
                  ],
                  'limit': 25,
                  'offset': 25,
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }

            // Full page of 25 items so `hasMore == true`
            final items = List.generate(
              25,
              (i) => _saleSummaryJson(
                id: '77777777-7777-4777-8777-7777777777${i.toString().padLeft(2, '0')}',
                folio: 'VTA-${(i + 1).toString().padLeft(6, '0')}',
              ),
            );
            return http.Response(
              jsonEncode({'items': items, 'limit': 25, 'offset': 0}),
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
        await tester.tap(find.text('Ventas'));
        await tester.pumpAndSettle();

        expect(find.text('VTA-000001'), findsOneWidget);
        expect(find.byKey(const Key('sales_history_next_page')), findsOneWidget);

        // Next page
        await tester.tap(find.byKey(const Key('sales_history_next_page')));
        await tester.pumpAndSettle();
        expect(find.text('VTA-000026'), findsOneWidget);

        // Filter non-existent folio -> empty state
        await tester.enterText(
          find.byKey(const Key('sales_folio_filter')),
          'VTA-000099',
        );
        await tester.tap(find.byKey(const Key('sales_apply_folio_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('No hay ventas registradas para los filtros seleccionados.'),
          findsOneWidget,
        );

        // Trigger error on clear -> retry recovers
        failNextList = true;
        await tester.tap(find.byKey(const Key('sales_clear_filters_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sales_history_retry_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('sales_history_retry_button')));
        await tester.pumpAndSettle();
        expect(find.text('VTA-000001'), findsOneWidget);
      },
    );

    testWidgets('EMPLOYEE ve Nueva venta pero no ve el historial de Ventas', (
      tester,
    ) async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-emp',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': _empId,
                'business_id': _bizId,
                'name': 'Cajera Uno',
                'email': 'emp@demo.local',
                'role': 'EMPLOYEE',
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
        return http.Response(
          jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpLoggedInApp(
        tester,
        client: client,
        email: 'emp@demo.local',
      );

      expect(find.text('Nueva venta'), findsOneWidget);
      expect(find.text('Ventas'), findsNothing);
    });
  });
}
