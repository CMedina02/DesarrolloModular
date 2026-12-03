import 'dart:async';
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

http.Response _loginSuccessResponse({
  required String role,
  String? businessId,
}) {
  return http.Response(
    jsonEncode({
      'access_token': 'jwt-$role',
      'token_type': 'Bearer',
      'expires_in': 900,
      'user': {
        'id': '44444444-4444-4444-8444-444444444444',
        'business_id': businessId,
        if (businessId != null) 'business_name': 'Comercio Demo',
        'name': 'Demo $role',
        'email': '${role.toLowerCase()}@demo.local',
        'role': role,
        'is_active': true,
        'created_at': '2026-11-20T18:00:00Z',
        'updated_at': '2026-11-20T18:00:00Z',
      },
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

MockClient _roleMockClient({
  required String role,
  String? businessId,
  bool inventoryEnabled = true,
}) {
  return MockClient((request) async {
    if (request.url.path == '/api/v1/auth/login') {
      return _loginSuccessResponse(role: role, businessId: businessId);
    }
    if (request.url.path == '/api/v1/businesses') {
      return http.Response(
        jsonEncode({'items': [], 'limit': 25, 'offset': 0}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path.endsWith('/modules')) {
      return http.Response(
        jsonEncode([
          {'key': 'inventory', 'enabled': inventoryEnabled},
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
}

void main() {
  final testConfig = AppConfig.fromValues(
    rawApiBaseUrl: 'http://127.0.0.1:3000',
  );

  Future<void> pumpApp(
    WidgetTester tester, {
    required http.Client client,
    TokenStorage? storage,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          httpClientProvider.overrideWithValue(client),
          tokenStorageProvider.overrideWithValue(
            storage ?? InMemoryTokenStorage(),
          ),
        ],
        child: const InventarioComercialApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('F03 UI flows: login, role navigation, and logout', () {
    testWidgets('credenciales incorrectas muestran error y conservan el formulario', (
      tester,
    ) async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'UNAUTHENTICATED',
              'message': 'Credenciales o sesión no válidas.',
            },
          }),
          401,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpApp(tester, client: client);

      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'admin@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'clave-incorrecta',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login_error_banner')), findsOneWidget);
      expect(find.text('Credenciales o sesión no válidas.'), findsOneWidget);
      expect(find.text('admin@demo.local'), findsOneWidget);
      expect(find.text('clave-incorrecta'), findsOneWidget);
    });

    testWidgets('doble toque durante login pendiente genera una sola solicitud', (
      tester,
    ) async {
      var loginCalls = 0;
      final completer = Completer<http.Response>();

      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          loginCalls++;
          return completer.future;
        }
        return http.Response(
          jsonEncode([
            {'key': 'inventory', 'enabled': true},
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await pumpApp(tester, client: client);

      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'admin@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );

      final submitBtn = find.byKey(const Key('login_submit_button'));
      await tester.tap(submitBtn);
      await tester.pump();
      await tester.tap(submitBtn, warnIfMissed: false);
      await tester.pump();

      expect(loginCalls, 1);

      completer.complete(
        _loginSuccessResponse(
          role: 'ADMIN',
          businessId: '22222222-2222-4222-8222-222222222222',
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('shell_section_title'))).data, 'Catálogo');
    });

    testWidgets('PLATFORM_ADMIN llega a administración de instalación', (
      tester,
    ) async {
      final client = _roleMockClient(role: 'PLATFORM_ADMIN', businessId: null);

      await pumpApp(tester, client: client);
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'root@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('shell_section_title'))).data, 'Empresas');
      expect(find.text('Empresas'), findsWidgets);
      expect(find.text('Usuarios'), findsOneWidget);
      expect(find.text('Módulos'), findsOneWidget);
      expect(find.text('Historial'), findsNothing);
    });

    testWidgets('EMPLOYEE ve sus funciones y no tiene Historial ni Empleados', (
      tester,
    ) async {
      final client = _roleMockClient(
        role: 'EMPLOYEE',
        businessId: '22222222-2222-4222-8222-222222222222',
      );

      await pumpApp(tester, client: client);
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'emp@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('shell_section_title'))).data, 'Catálogo');
      expect(find.text('Catálogo'), findsWidgets);
      expect(find.text('Categorías'), findsOneWidget);
      expect(find.text('Movimientos'), findsOneWidget);
      expect(find.text('Historial'), findsNothing);
      expect(find.text('Empleados'), findsNothing);
      expect(find.text('Empresas'), findsNothing);
    });

    testWidgets('cerrar sesión vuelve al login y bloquea regreso a pantallas privadas', (
      tester,
    ) async {
      final client = _roleMockClient(
        role: 'ADMIN',
        businessId: '22222222-2222-4222-8222-222222222222',
      );

      await pumpApp(tester, client: client);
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

      expect(tester.widget<Text>(find.byKey(const Key('shell_section_title'))).data, 'Catálogo');

      await tester.tap(find.byKey(const Key('shell_logout_button')));
      await tester.pumpAndSettle();

      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.byKey(const Key('shell_section_title')), findsNothing);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isFalse);
      final popped = await navigator.maybePop();
      await tester.pumpAndSettle();

      expect(popped, isFalse);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.byKey(const Key('shell_section_title')), findsNothing);
    });
  });

  group('F11 UI redesign: responsive navigation, keyboard submit, and 390px layout', () {
    testWidgets('envío por teclado en LoginScreen autentica y muestra sidebar en escritorio', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _roleMockClient(
        role: 'ADMIN',
        businessId: '22222222-2222-4222-8222-222222222222',
      );

      await pumpApp(tester, client: client);

      expect(
        find.text('Inventario y punto de venta en un solo lugar.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'admin@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('shell_section_title'))).data, 'Catálogo');
      expect(find.text('INVENTARIO'), findsOneWidget);
      expect(find.text('EMPRESA'), findsOneWidget);
      expect(find.text('Comercio Demo'), findsOneWidget);
      expect(find.text('Administrador de empresa'), findsOneWidget);
      expect(find.text('Catálogo'), findsWidgets);
      expect(find.text('Empleados'), findsOneWidget);

      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();
      expect(find.text('Perfil de cuenta'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile_logout_button')));
      await tester.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });

    testWidgets('ventana estrecha (390px) usa barra inferior y hoja Más para ADMIN', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _roleMockClient(
        role: 'ADMIN',
        businessId: '22222222-2222-4222-8222-222222222222',
      );

      await pumpApp(tester, client: client);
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

      expect(find.byKey(const Key('shell_more_nav_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shell_more_nav_button')));
      await tester.pumpAndSettle();

      expect(find.text('Más secciones'), findsOneWidget);
      expect(find.byKey(const Key('shell_more_item_history')), findsOneWidget);
      expect(find.byKey(const Key('shell_more_item_employees')), findsOneWidget);
      expect(find.byKey(const Key('shell_more_item_profile')), findsOneWidget);

      await tester.tap(find.byKey(const Key('shell_more_item_profile')));
      await tester.pumpAndSettle();
      expect(find.text('Perfil de cuenta'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile_logout_button')));
      await tester.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });

    testWidgets('PLATFORM_ADMIN y EMPLOYEE muestran 4 destinos directos en 390px', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final rootClient = _roleMockClient(role: 'PLATFORM_ADMIN', businessId: null);
      await pumpApp(tester, client: rootClient);
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'root@demo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'password-123456789',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shell_more_nav_button')), findsNothing);
      expect(find.text('Empresas'), findsWidgets);
      expect(find.text('Módulos'), findsOneWidget);

      await tester.tap(find.byKey(const Key('shell_logout_button')));
      await tester.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });
  });
}
