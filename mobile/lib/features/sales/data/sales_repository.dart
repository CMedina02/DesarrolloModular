import 'package:inventario_comercial/core/models/sale.dart';
import 'package:inventario_comercial/core/network/api_client.dart';

/// Repository for Sales POS endpoints (`/businesses/{id}/sales`).
class SalesRepository {
  SalesRepository(this._apiClient);

  final ApiClient _apiClient;

  /// Confirms a sale atomically via `POST /businesses/{business_id}/sales`
  /// using the caller-provided [idempotencyKey] UUID.
  Future<Sale> confirmSale(
    String businessId, {
    required String idempotencyKey,
    required SaleCreateRequest request,
  }) async {
    final json = await _apiClient.postJson(
      '/businesses/$businessId/sales',
      headers: {'Idempotency-Key': idempotencyKey},
      body: request.toJson(),
    );
    return Sale.fromJson(json);
  }
}
