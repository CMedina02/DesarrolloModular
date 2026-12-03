import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/core/models/paginated_list.dart';
import 'package:inventario_comercial/core/models/sale.dart';
import 'package:inventario_comercial/core/network/api_client_provider.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/sales/data/sales_repository.dart';

final salesRepositoryProvider = Provider<SalesRepository>(
  (ref) => SalesRepository(ref.watch(apiClientProvider)),
);

@immutable
class SalesHistoryQuery {
  const SalesHistoryQuery({
    required this.businessId,
    this.limit = 25,
    this.offset = 0,
    this.sellerId,
    this.folio,
    this.from,
    this.to,
  });

  final String businessId;
  final int limit;
  final int offset;
  final String? sellerId;
  final String? folio;
  final DateTime? from;
  final DateTime? to;

  @override
  bool operator ==(Object other) {
    return other is SalesHistoryQuery &&
        other.businessId == businessId &&
        other.limit == limit &&
        other.offset == offset &&
        other.sellerId == sellerId &&
        other.folio == folio &&
        other.from == from &&
        other.to == to;
  }

  @override
  int get hashCode =>
      Object.hash(businessId, limit, offset, sellerId, folio, from, to);
}

/// Paginated & filtered sales history (`GET /businesses/{id}/sales`).
final salesHistoryProvider = FutureProvider.autoDispose
    .family<PaginatedList<SaleSummary>, SalesHistoryQuery>(
  (ref, query) async {
    return runWithSessionGuard(
      ref,
      () => ref.watch(salesRepositoryProvider).listSales(
            query.businessId,
            limit: query.limit,
            offset: query.offset,
            sellerId: query.sellerId,
            folio: query.folio,
            from: query.from,
            to: query.to,
          ),
    );
  },
  retry: (_, _) => null,
);

/// Full sale detail with historical line items (`GET /businesses/{id}/sales/{sale_id}`).
final saleDetailProvider = FutureProvider.autoDispose
    .family<Sale, ({String businessId, String saleId})>(
  (ref, params) async {
    return runWithSessionGuard(
      ref,
      () => ref
          .watch(salesRepositoryProvider)
          .getSaleDetail(params.businessId, params.saleId),
    );
  },
  retry: (_, _) => null,
);
