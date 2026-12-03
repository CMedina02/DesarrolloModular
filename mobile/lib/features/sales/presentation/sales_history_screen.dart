import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/models/business_time.dart';
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/models/sale.dart';
import 'package:inventario_comercial/core/models/user.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/sales/application/sales_providers.dart';
import 'package:timezone/timezone.dart' as tz;

/// Paginated & filtered sales history screen (`GET /businesses/{id}/sales`, `ADMIN` only).
class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({
    super.key,
    required this.currentUser,
  });

  final User currentUser;

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  static const int _pageSize = 25;
  static final RegExp _folioPattern =
      RegExp(r'^VTA-(?:[0-9]{6}|[1-9][0-9]{6,18})$');

  final _folioController = TextEditingController();
  String? _appliedFolio;
  String? _folioError;
  String? _selectedSellerId;
  DateTime? _fromDate;
  DateTime? _toDate;
  int _offset = 0;
  int _filterResetTick = 0;

  String get _businessId => widget.currentUser.businessId!;
  bool get _isAdmin => widget.currentUser.role == UserRole.admin;
  tz.Location get _businessLocation => businessLocation(widget.currentUser.businessTimeZone);

  bool get _hasInvalidDateRange =>
      _fromDate != null && _toDate != null && _toDate!.isBefore(_fromDate!);

  bool get _hasActiveFilters =>
      _appliedFolio != null ||
      _folioController.text.trim().isNotEmpty ||
      _selectedSellerId != null ||
      _fromDate != null ||
      _toDate != null;

  SalesHistoryQuery get _currentQuery => SalesHistoryQuery(
        businessId: _businessId,
        limit: _pageSize,
        offset: _offset,
        sellerId: _selectedSellerId,
        folio: _appliedFolio,
        from: businessDateBoundary(_fromDate, _businessLocation),
        to: businessDateBoundary(_toDate, _businessLocation, nextDay: true),
      );

  @override
  void dispose() {
    _folioController.dispose();
    super.dispose();
  }

  void _applyFolioFilter() {
    final trimmed = _folioController.text.trim().toUpperCase();
    if (trimmed.isEmpty) {
      setState(() {
        _appliedFolio = null;
        _folioError = null;
        _offset = 0;
      });
      return;
    }

    if (!_folioPattern.hasMatch(trimmed)) {
      setState(() {
        _folioError = 'Formato de folio inválido. Usa por ejemplo VTA-000042.';
      });
      return;
    }

    setState(() {
      _folioController.text = trimmed;
      _appliedFolio = trimmed;
      _folioError = null;
      _offset = 0;
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final today = tz.TZDateTime.now(_businessLocation);
    final initial = (isFrom ? _fromDate : _toDate) ?? DateTime(today.year, today.month, today.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year + 5, 12, 31),
    );
    if (picked == null || !mounted) return;

    final calendarDate = DateTime.utc(picked.year, picked.month, picked.day);
    setState(() {
      if (isFrom) {
        _fromDate = calendarDate;
      } else {
        _toDate = calendarDate;
      }
      _offset = 0;
    });
  }

  void _clearFilters() {
    _folioController.clear();
    setState(() {
      _appliedFolio = null;
      _folioError = null;
      _selectedSellerId = null;
      _fromDate = null;
      _toDate = null;
      _offset = 0;
      _filterResetTick++;
    });
  }

  String _formatDateLabel(DateTime? date) {
    if (date == null) return 'Sin fecha';
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _formatTimestamp(DateTime dt) {
    final local = tz.TZDateTime.from(dt, _businessLocation);
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${_formatDateLabel(local)} $hh:$mm ${local.timeZoneName}';
  }

  Future<void> _openDetail(SaleSummary summary) async {
    await showDialog<void>(
      context: context,
      builder: (_) => SaleDetailDialog(
        businessId: _businessId,
        saleId: summary.id,
        fallbackFolio: summary.folio,
        formatTimestamp: _formatTimestamp,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdmin) {
      return const AppStateCard(
        icon: Icons.lock_outline,
        title: 'Acceso restringido',
        message: 'El historial de ventas está reservado para el rol ADMIN.',
      );
    }

    final usersAsync = ref.watch(businessUsersProvider(_businessId));
    final sellers = <User>[
      widget.currentUser,
      ...(usersAsync.asData?.value.items ?? const <User>[])
          .where((u) => u.id != widget.currentUser.id),
    ];

    return Column(
      children: [
        const AppPageHeader(
          title: 'Historial de ventas',
          subtitle: 'Consulta ventas confirmadas por folio, vendedor o fecha.',
        ),
        AppFilterSurface(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 460;
              final fieldWidth = narrow ? constraints.maxWidth : 210.0;

              return Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: fieldWidth,
                    child: TextField(
                      key: const Key('sales_folio_filter'),
                      controller: _folioController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Folio',
                        hintText: 'VTA-000042',
                        isDense: true,
                        suffixIcon: IconButton(
                          key: const Key('sales_apply_folio_button'),
                          tooltip: 'Buscar folio',
                          icon: const Icon(Icons.search, size: 18),
                          onPressed: _applyFolioFilter,
                        ),
                      ),
                      onSubmitted: (_) => _applyFolioFilter(),
                    ),
                  ),
                  SizedBox(
                    width: fieldWidth,
                    child: KeyedSubtree(
                      key: ValueKey('sales_seller_$_filterResetTick'),
                      child: DropdownButtonFormField<String?>(
                        key: const Key('sales_seller_filter'),
                        initialValue: _selectedSellerId,
                        isExpanded: true,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Vendedor',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Todos'),
                          ),
                          ...sellers.map(
                            (u) => DropdownMenuItem<String?>(
                              value: u.id,
                              child: Text(
                                u.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          setState(() {
                            _selectedSellerId = value;
                            _offset = 0;
                          });
                        },
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('sales_from_button'),
                    onPressed: () => _pickDate(isFrom: true),
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text('Desde: ${_formatDateLabel(_fromDate)}'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('sales_to_button'),
                    onPressed: () => _pickDate(isFrom: false),
                    icon: const Icon(Icons.event, size: 18),
                    label: Text('Hasta: ${_formatDateLabel(_toDate)}'),
                  ),
                  if (_hasActiveFilters)
                    TextButton.icon(
                      key: const Key('sales_clear_filters_button'),
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.clear),
                      label: const Text('Limpiar filtros'),
                    ),
                ],
              );
            },
          ),
        ),
        if (_folioError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: AppErrorBanner(
              key: const Key('sales_folio_error'),
              message: _folioError!,
            ),
          ),
        if (_hasInvalidDateRange)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: AppErrorBanner(
              key: Key('sales_date_error'),
              message:
                  'La fecha final debe ser igual o posterior a la inicial.',
            ),
          ),
        Expanded(
          child: (_hasInvalidDateRange || _folioError != null)
              ? const SizedBox.shrink()
              : _SalesHistoryListBody(
                  query: _currentQuery,
                  offset: _offset,
                  formatTimestamp: _formatTimestamp,
                  onTapItem: _openDetail,
                  onPreviousPage: () => setState(
                    () => _offset = (_offset - _pageSize).clamp(0, _offset),
                  ),
                  onNextPage: () => setState(() => _offset += _pageSize),
                ),
        ),
      ],
    );
  }
}

class _SalesHistoryListBody extends ConsumerWidget {
  const _SalesHistoryListBody({
    required this.query,
    required this.offset,
    required this.formatTimestamp,
    required this.onTapItem,
    required this.onPreviousPage,
    required this.onNextPage,
  });

  final SalesHistoryQuery query;
  final int offset;
  final String Function(DateTime) formatTimestamp;
  final ValueChanged<SaleSummary> onTapItem;
  final VoidCallback onPreviousPage;
  final VoidCallback onNextPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(salesHistoryProvider(query));
    final theme = Theme.of(context);

    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) {
        final message = error is ApiException
            ? error.userMessage
            : 'No se pudo consultar el historial de ventas.';
        return AppStateCard(
          icon: Icons.error_outline,
          iconColor: theme.colorScheme.error,
          title: 'Error al consultar ventas',
          message: message,
          action: FilledButton.icon(
            key: const Key('sales_history_retry_button'),
            onPressed: () => ref.invalidate(salesHistoryProvider(query)),
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        );
      },
      data: (page) {
        if (page.items.isEmpty && offset == 0) {
          return const AppStateCard(
            icon: Icons.receipt_long_outlined,
            title: 'Sin ventas registradas',
            message:
                'No hay ventas registradas para los filtros seleccionados.',
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                itemCount: page.items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final sale = page.items[index];
                  final paymentIcon = switch (sale.payment.method) {
                    PaymentMethod.cash => Icons.payments_outlined,
                    PaymentMethod.card => Icons.credit_card_outlined,
                    PaymentMethod.transfer => Icons.account_balance_outlined,
                  };

                  return Card(
                    child: InkWell(
                      key: Key('sale_row_${sale.folio}'),
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      onTap: () => onTapItem(sale),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Row(
                          children: [
                            const AppBrandMark(
                              size: 40,
                              icon: Icons.receipt_long_outlined,
                              backgroundColor: AppColors.primaryContainer,
                              foregroundColor: AppColors.primaryDark,
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          sale.folio,
                                          style: AppTextStyles.mono(
                                            theme.textTheme.titleMedium,
                                          ).copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Text(
                                        '\$${sale.total} ${sale.currency}',
                                        style: AppTextStyles.tabular(
                                          theme.textTheme.titleMedium,
                                        ).copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${sale.sellerName} · ${formatTimestamp(sale.createdAt)}',
                                    style: theme.textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      AppStatusBadge(
                                        label: sale.payment.method.label,
                                        tone: AppStatusTone.info,
                                        icon: paymentIcon,
                                      ),
                                      if (sale.payment.changeAmount != null)
                                        AppStatusBadge(
                                          label:
                                              'Cambio: \$${sale.payment.changeAmount}',
                                          tone: AppStatusTone.success,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            const Icon(
                              Icons.chevron_right,
                              color: AppColors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (offset > 0 || page.hasMore)
              AppPaginationBar(
                offset: offset,
                hasMore: page.hasMore,
                prevKey: const Key('sales_history_prev_page'),
                nextKey: const Key('sales_history_next_page'),
                onPrevious: offset > 0 ? onPreviousPage : null,
                onNext: page.hasMore ? onNextPage : null,
              ),
          ],
        );
      },
    );
  }
}

/// Receipt detail dialog fetching `GET /businesses/{business_id}/sales/{sale_id}`.
class SaleDetailDialog extends ConsumerWidget {
  const SaleDetailDialog({
    super.key,
    required this.businessId,
    required this.saleId,
    required this.fallbackFolio,
    required this.formatTimestamp,
  });

  final String businessId;
  final String saleId;
  final String fallbackFolio;
  final String Function(DateTime) formatTimestamp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(
      saleDetailProvider((businessId: businessId, saleId: saleId)),
    );
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text('Detalle de venta · $fallbackFolio'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: detailAsync.when(
          loading: () => const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => AppErrorBanner(
            message: error is ApiException
                ? error.userMessage
                : 'No se pudo cargar el detalle de la venta.',
          ),
          data: (sale) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    AppStatusBadge(
                      key: const Key('sale_detail_folio'),
                      label: sale.folio,
                      tone: AppStatusTone.info,
                      icon: Icons.receipt_long_outlined,
                    ),
                    AppStatusBadge(
                      label: sale.payment.method.label,
                      tone: AppStatusTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Vendedor: ${sale.sellerName}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Fecha: ${formatTimestamp(sale.createdAt)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Partidas (${sale.items.length})',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                ...sale.items.map(
                  (item) => Container(
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              '\$${item.lineTotal}',
                              style: AppTextStyles.tabular(
                                theme.textTheme.titleSmall,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'SKU: ${item.sku} · ${item.quantity} ${item.unit.apiValue} × \$${item.unitPrice}',
                          style: AppTextStyles.tabular(
                            theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total', style: theme.textTheme.titleMedium),
                    Text(
                      '\$${sale.total} ${sale.currency}',
                      key: const Key('sale_detail_total'),
                      style: AppTextStyles.tabular(
                        theme.textTheme.titleLarge,
                      ).copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                if (sale.payment.receivedAmount != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Efectivo recibido', style: theme.textTheme.bodySmall),
                      Text(
                        '\$${sale.payment.receivedAmount}',
                        style: AppTextStyles.tabular(theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                ],
                if (sale.payment.changeAmount != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Cambio', style: theme.textTheme.bodySmall),
                      Text(
                        '\$${sale.payment.changeAmount}',
                        style: AppTextStyles.tabular(
                          theme.textTheme.bodySmall,
                        ).copyWith(
                          color: AppColors.success,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
