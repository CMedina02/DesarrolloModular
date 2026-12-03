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
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/models/user.dart';
import 'package:inventario_comercial/core/network/api_client_provider.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/auth/data/token_storage.dart';

void main() {
  final testConfig = AppConfig.fromValues(
    rawApiBaseUrl: 'http://127.0.0.1:3000',
  );

  const bizA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const bizB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

  Future<void> pumpLoggedInApp(
    WidgetTester tester, {
    required http.Client client,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          httpClientProvider.overrideWithValue(client),
          tokenStorageProvider.overrideWithValue(
            InMemoryTokenStorage(initialToken: 'active-jwt'),
          ),
        ],
        child: const InventarioComercialApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('F04: Administración de empresas, usuarios y módulos', () {
    testWidgets('Usuarios vuelve a consultar el alcance cuando cambia la cuenta', (tester) async {
      Map<String, dynamic> user(String id, String name, String role, String? businessId) => {
        'id': id,
        'business_id': businessId,
        'name': name,
        'email': '$id@demo.test',
        'role': role,
        'is_active': true,
        'created_at': '2026-11-20T18:00:00Z',
        'updated_at': '2026-11-20T18:00:00Z',
      };
      final admin = user('admin', 'Administración Demo', 'ADMIN', bizA);
      final employee = user('employee', 'Operación Demo', 'EMPLOYEE', bizA);
      final platform = user('platform', 'Plataforma Demo', 'PLATFORM_ADMIN', null);
      Map<String, dynamic> page(List<Map<String, dynamic>> items) => {
        'items': items, 'limit': 25, 'offset': 0,
      };
      final client = MockClient((request) async {
        final path = request.url.path;
        final Object body;
        if (path == '/api/v1/auth/me') {
          body = admin;
        } else if (path == '/api/v1/auth/login') {
          final isPlatform = (jsonDecode(request.body) as Map)['email'] == 'platform@demo.test';
          body = {
            'access_token': isPlatform ? 'platform-jwt' : 'company-jwt',
            'token_type': 'Bearer',
            'expires_in': 900,
            'user': isPlatform ? platform : admin,
          };
        } else if (path == '/api/v1/businesses') {
          body = page([{
            'id': bizA, 'name': 'Comercio Demo', 'is_active': true,
            'created_at': '2026-11-20T18:00:00Z',
            'updated_at': '2026-11-20T18:00:00Z',
          }]);
        } else if (path.endsWith('/users')) {
          final isPlatform = request.headers['authorization'] == 'Bearer platform-jwt';
          body = page([if (isPlatform) admin, employee]);
        } else if (path.endsWith('/modules')) {
          body = [{'key': 'inventory', 'enabled': true}];
        } else {
          body = page([]);
        }
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      });

      Future<void> switchAccount(String email, String destination) async {
        await tester.tap(find.byKey(const Key('shell_logout_button')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('login_email_field')), email);
        await tester.enterText(find.byKey(const Key('login_password_field')), 'Demo-clave123');
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('shell_nav_$destination')));
        await tester.pumpAndSettle();
      }

      await pumpLoggedInApp(tester, client: client);
      await tester.tap(find.byKey(const Key('shell_nav_employees')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Operación Demo'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Administración Demo'), findsNothing);

      await switchAccount('platform@demo.test', 'users');
      expect(find.widgetWithText(ListTile, 'Operación Demo'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Administración Demo'), findsOneWidget);

      await switchAccount('admin@demo.test', 'employees');
      expect(find.widgetWithText(ListTile, 'Operación Demo'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Administración Demo'), findsNothing);
    });

    testWidgets(
      'PLATFORM_ADMIN activa Inventario por empresa y puede cambiar roles',
      (tester) async {
        final businesses = <Map<String, dynamic>>[
          {
            'id': bizB,
            'name': 'Comercio Beta',
            'is_active': true,
            'created_at': '2026-11-20T18:00:00Z',
            'updated_at': '2026-11-20T18:00:00Z',
          },
        ];
        final moduleStates = <String, bool>{
          bizA: false,
          bizB: false,
        };
        final companyUser = <String, dynamic>{
          'id': '44444444-4444-4444-8444-444444444444',
          'business_id': bizA,
          'name': 'Usuario Alfa',
          'email': 'usuario@alfa.local',
          'role': 'EMPLOYEE',
          'is_active': true,
          'created_at': '2026-11-20T18:00:00Z',
          'updated_at': '2026-11-20T18:00:00Z',
        };

        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            return http.Response(
              jsonEncode({
                'id': '11111111-1111-4111-8111-111111111111',
                'business_id': null,
                'name': 'Root Admin',
                'email': 'root@demo.local',
                'role': 'PLATFORM_ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'items': businesses,
                'limit': 25,
                'offset': 0,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final created = {
              'id': bizA,
              'name': body['name'],
              'is_active': body['is_active'] ?? true,
              'created_at': '2026-11-20T19:00:00Z',
              'updated_at': '2026-11-20T19:00:00Z',
            };
            businesses.add(created);
            return http.Response(
              jsonEncode(created),
              201,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/modules' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode([
                {'key': 'inventory', 'enabled': moduleStates[bizA]},
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path ==
                  '/api/v1/businesses/$bizA/modules/inventory' &&
              request.method == 'PUT') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            moduleStates[bizA] = body['enabled'] as bool;
            return http.Response(
              jsonEncode({'key': 'inventory', 'enabled': moduleStates[bizA]}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/users' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({'items': [companyUser], 'limit': 25, 'offset': 0}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/users/${companyUser['id']}' &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            companyUser['role'] = body['role'];
            return http.Response(jsonEncode(companyUser), 200,
                headers: {'content-type': 'application/json'});
          }

          return http.Response('Not found', 404);
        });

        await pumpLoggedInApp(tester, client: client);

        expect(find.text('Comercio Beta'), findsOneWidget);

        // Create new business "Comercio Alfa"
        await tester.tap(find.byKey(const Key('create_business_fab')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('business_name_field')),
          'Comercio Alfa',
        );
        await tester.tap(find.byKey(const Key('business_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('Comercio Alfa'), findsOneWidget);

        // Navigate to Módulos tab and enable inventory for Comercio Alfa
        await tester.tap(find.text('Módulos'));
        await tester.pumpAndSettle();

        final switchFinder = find.byKey(const Key('inventory_module_switch'));
        expect(switchFinder, findsOneWidget);
        expect(moduleStates[bizA], isFalse);

        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(moduleStates[bizA], isTrue);
        expect(moduleStates[bizB], isFalse);

        await tester.tap(find.text('Usuarios'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('user_actions_${companyUser['id']}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Editar cuenta'));
        await tester.pumpAndSettle();
        final roleField = find.byKey(const Key('user_role_field'));
        expect(roleField, findsOneWidget);
        await tester.tap(roleField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Administrador de empresa').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('user_save_button')));
        await tester.pumpAndSettle();
        expect(companyUser['role'], 'ADMIN');
      },
    );

    testWidgets(
      'ADMIN crea y edita empleados sin selector de rol',
      (tester) async {
        final users = <Map<String, dynamic>>[
          {
            'id': '33333333-3333-4333-8333-333333333333',
            'business_id': bizA,
            'name': 'Empleado Uno',
            'email': 'emp1@alfa.local',
            'role': 'EMPLOYEE',
            'is_active': true,
            'created_at': '2026-11-20T18:00:00Z',
            'updated_at': '2026-11-20T18:00:00Z',
          },
        ];

        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            return http.Response(
              jsonEncode({
                'id': '22222222-2222-4222-8222-222222222222',
                'business_id': bizA,
                'name': 'Admin Alfa',
                'email': 'admin@alfa.local',
                'role': 'ADMIN',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/modules') {
            return http.Response(
              jsonEncode([
                {'key': 'inventory', 'enabled': true},
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/users' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({'items': users, 'limit': 25, 'offset': 0}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/users' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['role'], 'EMPLOYEE');
            final created = {
              'id': '55555555-5555-4555-8555-555555555555',
              'business_id': bizA,
              'name': body['name'],
              'email': body['email'],
              'role': body['role'],
              'is_active': true,
              'created_at': '2026-11-20T19:00:00Z',
              'updated_at': '2026-11-20T19:00:00Z',
            };
            users.add(created);
            return http.Response(
              jsonEncode(created),
              201,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.url.path == '/api/v1/businesses/$bizA/users/${users.first['id']}' &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body.containsKey('role'), isFalse);
            users.first.addAll(body);
            return http.Response(jsonEncode(users.first), 200,
                headers: {'content-type': 'application/json'});
          }

          return http.Response('Not found', 404);
        });

        await pumpLoggedInApp(tester, client: client);

        // Navigate to Empleados
        await tester.tap(find.text('Empleados'));
        await tester.pumpAndSettle();

        expect(find.text('Empleado Uno'), findsOneWidget);

        // Open create employee form
        await tester.tap(find.byKey(const Key('create_user_fab')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('user_role_field')), findsNothing);

        await tester.enterText(
          find.byKey(const Key('user_name_field')),
          'Empleado Dos',
        );
        await tester.enterText(
          find.byKey(const Key('user_email_field')),
          'emp2@alfa.local',
        );
        await tester.enterText(
          find.byKey(const Key('user_password_field')),
          '🔒' * 7,
        );
        await tester.tap(find.byKey(const Key('user_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('La contraseña debe tener al menos 8 caracteres.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('user_password_field')),
          '🔒' * 8,
        );
        await tester.tap(find.byKey(const Key('user_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('Empleado Dos'), findsOneWidget);

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        final employeeRow = find.widgetWithText(ListTile, 'Empleado Uno');
        expect(find.descendant(of: employeeRow, matching: find.text('Ventas')), findsOneWidget);
        await tester.tap(find.byKey(Key('user_actions_${users.first['id']}')));
        await tester.pumpAndSettle();
        expect(find.text('Restablecer contraseña'), findsOneWidget);
        await tester.tap(find.text('Editar empleado'));
        await tester.pumpAndSettle();
        expect(find.text('Editar empleado'), findsOneWidget);
        expect(find.text('Datos de la cuenta'), findsOneWidget);
        expect(find.text('Cuenta activa'), findsOneWidget);
        expect(find.byKey(const Key('user_role_field')), findsNothing);
        expect(find.byKey(const Key('user_password_field')), findsNothing);
        await tester.enterText(find.byKey(const Key('user_name_field')), 'Operación Uno');
        for (final access in ['view_inventory', 'register_movements']) {
          final checkbox = find.byKey(Key('employee_access_$access'));
          await tester.ensureVisible(checkbox);
          await tester.tap(checkbox);
          await tester.pumpAndSettle();
        }
        expect(find.byKey(const Key('user_save_button')).hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const Key('user_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('Operación Uno'), findsOneWidget);
        expect(users.first['role'], 'EMPLOYEE');
        expect(users.first['employee_access'], ['confirm_sales']);
        final updatedRow = find.widgetWithText(ListTile, 'Operación Uno');
        expect(find.descendant(of: updatedRow, matching: find.text('Inventario')), findsNothing);
        expect(find.descendant(of: updatedRow, matching: find.text('Ventas')), findsOneWidget);
      },
    );

    test('servidor devuelve 403 si ADMIN intenta crear rol ADMIN directo', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'FORBIDDEN',
              'message': 'ADMIN solo puede gestionar cuentas EMPLOYEE.',
            },
          }),
          403,
          headers: {'content-type': 'application/json'},
        );
      });

      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          httpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      expect(
        () => container.read(adminRepositoryProvider).createUser(
              bizA,
              const UserCreateRequest(
                name: 'Intento Admin',
                email: 'otro@alfa.local',
                role: UserRole.admin,
                password: 'PasswordSeguro12345!',
              ),
            ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.isForbidden, 'isForbidden', isTrue),
        ),
      );
    });

    testWidgets(
      'en móvil el menú sigue los permisos actualizados de la misma sesión',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var access = ['confirm_sales'];
        final client = MockClient((request) async {
          final path = request.url.path;
          final Object body;
          if (path == '/api/v1/auth/me') {
            body = {
              'id': '66666666-6666-4666-8666-666666666666',
              'business_id': bizA,
              'name': 'Turno de caja',
              'email': 'caja@alfa.local',
              'role': 'EMPLOYEE',
              'is_active': true,
              'employee_access': access,
              'created_at': '2026-11-20T18:00:00Z',
              'updated_at': '2026-11-20T18:00:00Z',
            };
          } else if (path == '/api/v1/businesses/$bizA/modules') {
            body = [
              {'key': 'inventory', 'enabled': true},
              {'key': 'sales', 'enabled': true},
            ];
          } else {
            body = {'items': [], 'limit': 25, 'offset': 0};
          }
          return http.Response(jsonEncode(body), 200,
              headers: {'content-type': 'application/json'});
        });

        await pumpLoggedInApp(tester, client: client);
        Finder item(String label) => find.widgetWithText(NavigationDestination, label);
        expect(item('Nueva venta'), findsOneWidget);
        expect(item('Catálogo'), findsNothing);
        expect(item('Movimientos'), findsNothing);

        access = ['view_inventory', 'register_movements'];
        await tester.pump(const Duration(seconds: 30));
        await tester.pumpAndSettle();
        expect(item('Catálogo'), findsOneWidget);
        expect(item('Categorías'), findsOneWidget);
        expect(item('Movimientos'), findsOneWidget);
        expect(item('Nueva venta'), findsNothing);

        access = [];
        await tester.pump(const Duration(seconds: 30));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Perfil de cuenta'), findsOneWidget);
        expect(find.text('Iniciar sesión'), findsNothing);
      },
    );

    testWidgets(
      'EMPLOYEE ve estado deshabilitado cuando Inventario está apagado',
      (tester) async {
        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            return http.Response(
              jsonEncode({
                'id': '66666666-6666-4666-8666-666666666666',
                'business_id': bizA,
                'name': 'Empleado Alfa',
                'email': 'emp@alfa.local',
                'role': 'EMPLOYEE',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/businesses/$bizA/modules') {
            return http.Response(
              jsonEncode([
                {'key': 'inventory', 'enabled': false},
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('Not found', 404);
        });

        await pumpLoggedInApp(tester, client: client);

        expect(find.byKey(const Key('inventory_disabled_banner')), findsOneWidget);
        expect(find.text('Módulo Inventario deshabilitado'), findsOneWidget);
      },
    );

    testWidgets(
      'empresa desactivada provoca 401 y regresa al usuario a LoginScreen',
      (tester) async {
        final client = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            return http.Response(
              jsonEncode({
                'id': '66666666-6666-4666-8666-666666666666',
                'business_id': bizA,
                'name': 'Empleado Alfa',
                'email': 'emp@alfa.local',
                'role': 'EMPLOYEE',
                'is_active': true,
                'created_at': '2026-11-20T18:00:00Z',
                'updated_at': '2026-11-20T18:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/businesses/$bizA/modules') {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'UNAUTHENTICATED',
                  'message': 'La empresa fue desactivada.',
                },
              }),
              401,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('Not found', 404);
        });

        await pumpLoggedInApp(tester, client: client);

        expect(find.text('Iniciar sesión'), findsOneWidget);
        expect(find.text('La empresa fue desactivada.'), findsOneWidget);
      },
    );
  });
}
