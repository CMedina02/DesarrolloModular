import 'package:inventario_comercial/core/models/paginated_list.dart';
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

  /// Lists sales via `GET /businesses/{business_id}/sales` (`ADMIN` only).
  Future<PaginatedList<SaleSummary>> listSales(
    String businessId, {
    int limit = 25,
    int offset = 0,
    String? sellerId,
    String? folio,
    DateTime? from,
    DateTime? to,
  }) async {
    final query = <String, dynamic>{
      'limit': limit,
      'offset': offset,
    };
    if (sellerId != null && sellerId.isNotEmpty) {
      query['seller_id'] = sellerId;
    }
    if (folio != null && folio.isNotEmpty) {
      query['folio'] = folio;
    }
    if (from != null) {
      query['from'] = from.toUtc().toIso8601String();
    }
    if (to != null) {
      query['to'] = to.toUtc().toIso8601String();
    }

    final json = await _apiClient.getJson(
      '/businesses/$businessId/sales',
      queryParameters: query,
    );
    return PaginatedList.fromJson(json, SaleSummary.fromJson);
  }

  /// Fetches full sale receipt detail via `GET /businesses/{business_id}/sales/{sale_id}`.
  Future<Sale> getSaleDetail(String businessId, String saleId) async {
    final json = await _apiClient.getJson(
      '/businesses/$businessId/sales/$saleId',
    );
    return Sale.fromJson(json);
  }
}
