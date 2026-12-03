import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:inventario_comercial/core/models/enums.dart';

/// Exact integer-based monetary and quantity math aligned with B13/B15.
///
/// Avoids floating-point rounding drift by operating in integer cents and
/// thousandths (millis), rounding each line item half-up to the nearest cent.
abstract final class SaleMath {
  static final RegExp _amountPattern = RegExp(r'^(0|[1-9][0-9]{0,22})\.[0-9]{2}$');
  static final RegExp _quantityPattern = RegExp(r'^(0|[1-9][0-9]{0,10})(\.[0-9]{1,3})?$');

  /// Parses a validated `NUMERIC(x,2)` string like `"19.99"` into integer cents.
  static BigInt? tryParseCents(String raw) {
    final trimmed = raw.trim();
    if (!_amountPattern.hasMatch(trimmed)) {
      return null;
    }
    return BigInt.parse(trimmed.replaceAll('.', ''));
  }

  /// Parses flexible user cash input (e.g. `"200"`, `"200.5"`, `"200.50"`) into cents.
  static BigInt? tryParseFlexibleAmountCents(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'^(0|[1-9][0-9]{0,22})(?:\.([0-9]{1,2}))?$').firstMatch(trimmed);
    if (match == null) return null;
    final whole = match.group(1)!;
    final frac = (match.group(2) ?? '').padRight(2, '0');
    return BigInt.parse('$whole$frac');
  }

  /// Formats integer cents into `"0.00"` format.
  static String formatCents(BigInt cents) {
    final negative = cents.isNegative;
    final digits = cents.abs().toString().padLeft(3, '0');
    final formatted = '${digits.substring(0, digits.length - 2)}.${digits.substring(digits.length - 2)}';
    return negative ? '-$formatted' : formatted;
  }

  /// Parses a non-negative decimal quantity string into integer thousandths (millis).
  static BigInt? tryParseQuantityMillis(String raw) {
    final trimmed = raw.trim();
    if (!_quantityPattern.hasMatch(trimmed)) {
      return null;
    }
    final parts = trimmed.split('.');
    final whole = parts[0];
    final frac = (parts.length == 2 ? parts[1] : '').padRight(3, '0');
    return BigInt.parse('$whole$frac');
  }

  /// Formats integer thousandths (millis) for API (`"2.000"`, `"0.500"`).
  static String formatMillisApi(BigInt millis) {
    final digits = millis.abs().toString().padLeft(4, '0');
    return '${digits.substring(0, digits.length - 3)}.${digits.substring(digits.length - 3)}';
  }

  /// Formats integer thousandths for UI display (integers for PZA/CAJA, 3 decimals otherwise).
  static String formatMillisDisplay(BigInt millis, ProductUnit unit) {
    if (unit.requiresIntegerQuantity) {
      return (millis ~/ BigInt.from(1000)).toString();
    }
    return formatMillisApi(millis);
  }

  /// Computes a line total in cents: `round_half_up(unitPrice * quantity, 2)`.
  static BigInt lineTotalCents({
    required BigInt unitPriceCents,
    required BigInt quantityMillis,
  }) {
    return (unitPriceCents * quantityMillis + BigInt.from(500)) ~/
        BigInt.from(1000);
  }

  /// Generates a cryptographically random RFC 4122 UUIDv4 for `Idempotency-Key`.
  static String generateUuidV4([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}

@immutable
class SalePayment {
  const SalePayment({
    required this.method,
    this.receivedAmount,
    this.changeAmount,
  });

  final PaymentMethod method;
  final String? receivedAmount;
  final String? changeAmount;

  factory SalePayment.fromJson(Map<String, dynamic> json) {
    return SalePayment(
      method: PaymentMethod.fromApi(json['method'] as String),
      receivedAmount: json['received_amount'] as String?,
      changeAmount: json['change_amount'] as String?,
    );
  }
}

@immutable
class SalePaymentRequest {
  const SalePaymentRequest({
    required this.method,
    this.receivedAmount,
  });

  final PaymentMethod method;
  final String? receivedAmount;

  Map<String, dynamic> toJson() {
    if (method == PaymentMethod.cash) {
      return {
        'method': method.apiValue,
        'received_amount': receivedAmount,
      };
    }
    return {
      'method': method.apiValue,
    };
  }
}

@immutable
class SaleItemCreate {
  const SaleItemCreate({
    required this.productId,
    required this.quantity,
  });

  final String productId;
  final String quantity;

  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'quantity': quantity,
      };
}

@immutable
class SaleCreateRequest {
  const SaleCreateRequest({
    required this.items,
    required this.expectedTotal,
    required this.payment,
  });

  final List<SaleItemCreate> items;
  final String expectedTotal;
  final SalePaymentRequest payment;

  factory SaleCreateRequest.fromJson(Map<String, dynamic> json) {
    final payment = SalePayment.fromJson(json['payment'] as Map<String, dynamic>);
    return SaleCreateRequest(
      items: List.unmodifiable((json['items'] as List<dynamic>).map((entry) {
        final item = entry as Map<String, dynamic>;
        return SaleItemCreate(
          productId: item['product_id'] as String,
          quantity: item['quantity'] as String,
        );
      })),
      expectedTotal: json['expected_total'] as String,
      payment: SalePaymentRequest(
        method: payment.method,
        receivedAmount: payment.receivedAmount,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'items': items.map((i) => i.toJson()).toList(growable: false),
        'expected_total': expectedTotal,
        'payment': payment.toJson(),
      };
}

@immutable
class SaleItem {
  const SaleItem({
    required this.productId,
    required this.sku,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.movementId,
  });

  final String productId;
  final String sku;
  final String name;
  final ProductUnit unit;
  final String quantity;
  final String unitPrice;
  final String lineTotal;
  final String movementId;

  factory SaleItem.fromJson(Map<String, dynamic> json) {
    return SaleItem(
      productId: json['product_id'] as String,
      sku: json['sku'] as String,
      name: json['name'] as String,
      unit: ProductUnit.fromApi(json['unit'] as String),
      quantity: json['quantity'] as String,
      unitPrice: json['unit_price'] as String,
      lineTotal: json['line_total'] as String,
      movementId: json['movement_id'] as String,
    );
  }
}

@immutable
class SaleSummary {
  const SaleSummary({
    required this.id,
    required this.businessId,
    required this.folio,
    required this.sellerId,
    required this.sellerName,
    required this.createdAt,
    required this.currency,
    required this.total,
    required this.payment,
  });

  final String id;
  final String businessId;
  final String folio;
  final String sellerId;
  final String sellerName;
  final DateTime createdAt;
  final String currency;
  final String total;
  final SalePayment payment;

  factory SaleSummary.fromJson(Map<String, dynamic> json) {
    return SaleSummary(
      id: json['id'] as String,
      businessId: json['business_id'] as String,
      folio: json['folio'] as String,
      sellerId: json['seller_id'] as String,
      sellerName: json['seller_name'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      currency: json['currency'] as String,
      total: json['total'] as String,
      payment: SalePayment.fromJson(json['payment'] as Map<String, dynamic>),
    );
  }
}

@immutable
class Sale extends SaleSummary {
  const Sale({
    required super.id,
    required super.businessId,
    required super.folio,
    required super.sellerId,
    required super.sellerName,
    required super.createdAt,
    required super.currency,
    required super.total,
    required super.payment,
    required this.items,
  });

  final List<SaleItem> items;

  factory Sale.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>;
    return Sale(
      id: json['id'] as String,
      businessId: json['business_id'] as String,
      folio: json['folio'] as String,
      sellerId: json['seller_id'] as String,
      sellerName: json['seller_name'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      currency: json['currency'] as String,
      total: json['total'] as String,
      payment: SalePayment.fromJson(json['payment'] as Map<String, dynamic>),
      items: rawItems
          .map((item) => SaleItem.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}
