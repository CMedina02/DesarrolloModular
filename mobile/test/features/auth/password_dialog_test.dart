import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventario_comercial/features/auth/presentation/password_dialog.dart';

void main() {
  testWidgets(
    'valida confirmación y entrega ambas contraseñas sin recortarlas',
    (tester) async {
      final submissions = <(String, String)>[];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => PasswordDialog(
                      title: 'Cambiar mi contraseña',
                      requiresCurrentPassword: true,
                      onSave: (current, next) async =>
                          submissions.add((current, next)),
                    ),
                  ),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Anterior123');
      await tester.enterText(fields.at(1), ' Nueva123 ');
      await tester.enterText(fields.at(2), 'No coincide');
      await tester.tap(find.text('Guardar contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('Las contraseñas deben coincidir.'), findsOneWidget);
      expect(submissions, isEmpty);

      await tester.enterText(fields.at(2), ' Nueva123 ');
      await tester.tap(find.text('Guardar contraseña'));
      await tester.pumpAndSettle();
      expect(submissions, [('Anterior123', ' Nueva123 ')]);
      expect(find.byType(PasswordDialog), findsNothing);
    },
  );
}
