import 'package:flutter_test/flutter_test.dart';
import 'package:inventario_comercial/core/models/business_time.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  test('una venta nocturna en Mérida queda dentro de su día comercial', () {
    final merida = businessLocation('America/Merida');
    final date = DateTime.utc(2026, 12, 2);
    final sale = DateTime.utc(2026, 12, 3, 2, 1);
    final display = tz.TZDateTime.from(sale, merida);

    expect([display.day, display.hour, display.minute], [2, 20, 1]);
    expect(businessDateBoundary(date, merida), DateTime.utc(2026, 12, 2, 6));
    expect(
      businessDateBoundary(date, merida, nextDay: true),
      DateTime.utc(2026, 12, 3, 6),
    );
  });

  test('un día con cambio de horario conserva los límites correctos', () {
    final tijuana = businessLocation('America/Tijuana');
    final date = DateTime.utc(2026, 3, 8);
    final from = businessDateBoundary(date, tijuana)!;
    final to = businessDateBoundary(date, tijuana, nextDay: true)!;
    expect(to.difference(from), const Duration(hours: 23));
  });
}
