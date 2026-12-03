/// Contract enums aligned with `docs/api/openapi.yaml`.
enum UserRole {
  platformAdmin('PLATFORM_ADMIN', 'Administrador de plataforma'),
  admin('ADMIN', 'Administrador de empresa'),
  employee('EMPLOYEE', 'Empleado');

  const UserRole(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static UserRole fromApi(String value) {
    return UserRole.values.firstWhere(
      (role) => role.apiValue == value,
      orElse: () => throw FormatException('Unknown UserRole: $value'),
    );
  }
}

enum EmployeeAccess {
  viewInventory('view_inventory', 'Consultar inventario', 'Inventario'),
  registerMovements('register_movements', 'Registrar movimientos', 'Movimientos'),
  confirmSales('confirm_sales', 'Realizar ventas', 'Ventas');

  const EmployeeAccess(this.apiValue, this.label, this.shortLabel);
  final String apiValue;
  final String label;
  final String shortLabel;

  static const all = {viewInventory, registerMovements, confirmSales};
}

enum ModuleKey {
  inventory('inventory'),
  sales('sales');

  const ModuleKey(this.apiValue);
  final String apiValue;

  static ModuleKey fromApi(String value) {
    return ModuleKey.values.firstWhere(
      (key) => key.apiValue == value,
      orElse: () => throw FormatException('Unknown ModuleKey: $value'),
    );
  }
}

enum PaymentMethod {
  cash('CASH', 'Efectivo'),
  card('CARD', 'Tarjeta'),
  transfer('TRANSFER', 'Transferencia');

  const PaymentMethod(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static PaymentMethod fromApi(String value) {
    return PaymentMethod.values.firstWhere(
      (method) => method.apiValue == value,
      orElse: () => throw FormatException('Unknown PaymentMethod: $value'),
    );
  }
}

enum ProductUnit {
  pza('PZA'),
  caja('CAJA'),
  kg('KG'),
  m('M'),
  l('L');

  const ProductUnit(this.apiValue);
  final String apiValue;

  /// Discrete units (`PZA` and `CAJA`) only accept integer quantities.
  bool get requiresIntegerQuantity =>
      this == ProductUnit.pza || this == ProductUnit.caja;

  static ProductUnit fromApi(String value) {
    return ProductUnit.values.firstWhere(
      (unit) => unit.apiValue == value,
      orElse: () => throw FormatException('Unknown ProductUnit: $value'),
    );
  }
}

enum MovementType {
  entry('IN'),
  exit('OUT'),
  adjustment('ADJUSTMENT');

  const MovementType(this.apiValue);
  final String apiValue;

  static MovementType fromApi(String value) {
    return MovementType.values.firstWhere(
      (type) => type.apiValue == value,
      orElse: () => throw FormatException('Unknown MovementType: $value'),
    );
  }
}
