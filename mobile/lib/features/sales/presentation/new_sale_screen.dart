import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/config/app_config_provider.dart';
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/models/paginated_list.dart';
import 'package:inventario_comercial/core/models/product.dart';
import 'package:inventario_comercial/core/models/sale.dart';
import 'package:inventario_comercial/core/models/user.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/movements/application/movements_providers.dart';
import 'package:inventario_comercial/features/products/application/product_validators.dart';
import 'package:inventario_comercial/features/products/application/products_providers.dart';
import 'package:inventario_comercial/features/sales/application/sales_providers.dart';
import 'package:inventario_comercial/features/sales/data/pending_sale_storage.dart';

/// Point-of-Sale checkout screen (`POST /businesses/{business_id}/sales`).
///
/// Desktop (`>= 860px`) renders catalog and cart side-by-side; narrow viewports
/// (`~390px`) show the catalog with a sticky bottom cart bar that opens a modal
/// bottom sheet for quantities, payment method, and confirmation.
class NewSaleScreen extends ConsumerStatefulWidget {
  const NewSaleScreen({super.key, required this.currentUser});

  final User currentUser;

  @override
  ConsumerState<NewSaleScreen> createState() => _NewSaleScreenState();
}

class _NewSaleScreenState extends ConsumerState<NewSaleScreen> {
  final _searchController = TextEditingController();
  final _receivedController = TextEditingController();

  /// Map of `productId -> quantity in integer thousandths (millis)`.
  final Map<String, BigInt> _cartMillis = <String, BigInt>{};

  final Map<String, Product> _cartProducts = {};
  static const _pageSize = 25;
  String _searchQuery = '';
  int _catalogOffset = 0;
  Timer? _searchTimer;

  ProductsPageQuery get _catalogQuery => ProductsPageQuery(
    businessId: _businessId,
    limit: _pageSize,
    offset: _catalogOffset,
    isActive: true,
    search: _searchQuery,
  );

  void _applySearch(String text) {
    _searchTimer?.cancel();
    final query = text.trim();
    if (query == _searchQuery) return;
    void update() => setState(() {
      _searchQuery = query;
      _catalogOffset = 0;
    });
    if (query.isEmpty) {
      update();
    } else {
      _searchTimer = Timer(const Duration(milliseconds: 250), update);
    }
  }

  PaymentMethod _paymentMethod = PaymentMethod.cash;
  bool _submitting = false;
  String? _errorMessage;
  late final PendingSaleStorage _pendingStorage;
  PendingSale? _pendingSale;
  bool _loadingPending = true;
  bool _pendingLoadFailed = false;
  Sale? _confirmedSale;

  String get _businessId => widget.currentUser.businessId!;

  @override
  void initState() {
    super.initState();
    _pendingStorage = PendingSaleStorage(
      ref.read(appConfigProvider).apiBaseUrl,
      _businessId,
      widget.currentUser.id,
    );
    _loadPendingSale();
  }

  Future<void> _loadPendingSale() async {
    setState(() {
      _loadingPending = true;
      _pendingLoadFailed = false;
    });
    try {
      final pending = await _pendingStorage.read();
      if (!mounted) return;
      setState(() {
        _pendingSale = pending;
        if (pending != null) {
          for (final item in pending.request.items) {
            _cartMillis[item.productId] = SaleMath.tryParseQuantityMillis(item.quantity)!;
          }
          _paymentMethod = pending.request.payment.method;
          _receivedController.text = pending.request.payment.receivedAmount ?? '';
        }
        _loadingPending = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingPending = false;
        _pendingLoadFailed = true;
      });
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _receivedController.dispose();
    super.dispose();
  }

  BigInt _stepForUnit(ProductUnit unit) {
    return unit.requiresIntegerQuantity
        ? BigInt.from(1000)
        : BigInt.from(500);
  }

  void _addProduct(Product product) {
    if (_submitting || _pendingSale != null) return;
    final stockMillis =
        SaleMath.tryParseQuantityMillis(product.stockQuantity) ?? BigInt.zero;
    if (stockMillis <= BigInt.zero) return;

    final step = _stepForUnit(product.unit);
    final current = _cartMillis[product.id] ?? BigInt.zero;
    final next = current + step;

    setState(() {
      _confirmedSale = null;
      _errorMessage = null;
      _cartProducts[product.id] = product;
      if (current == BigInt.zero) {
        _cartMillis[product.id] = next <= stockMillis ? next : stockMillis;
      } else if (next <= stockMillis) {
        _cartMillis[product.id] = next;
      }
    });
  }

  void _adjustQuantity(Product product, BigInt deltaMillis) {
    if (_submitting || _pendingSale != null) return;
    final current = _cartMillis[product.id] ?? BigInt.zero;
    final next = current + deltaMillis;
    final stockMillis =
        SaleMath.tryParseQuantityMillis(product.stockQuantity) ?? BigInt.zero;

    setState(() {
      _confirmedSale = null;
      _errorMessage = null;
      if (next <= BigInt.zero) {
        _cartMillis.remove(product.id);
        _cartProducts.remove(product.id);
      } else if (deltaMillis < BigInt.zero || next <= stockMillis) {
        _cartMillis[product.id] = next;
      }
    });
  }

  Future<void> _editQuantityDialog(
    Product product, {
    VoidCallback? onUpdated,
  }) async {
    if (_submitting || _pendingSale != null) return;
    final current = _cartMillis[product.id] ?? BigInt.zero;
    final controller = TextEditingController(
      text: SaleMath.formatMillisDisplay(current, product.unit),
    );
    final formKey = GlobalKey<FormState>();

    final entered = await showDialog<BigInt>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Cantidad · ${product.name}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Form(
            key: formKey,
            child: TextFormField(
              key: Key('sale_qty_dialog_field_${product.id}'),
              controller: controller,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Cantidad (${product.unit.apiValue})',
                helperText: 'Disponible: ${product.stockQuantity} ${product.unit.apiValue}',
              ),
              validator: (value) {
                final err = ProductValidators.validateQuantity(
                  value,
                  unit: product.unit,
                  allowZero: false,
                  requiredField: true,
                );
                if (err != null) return err;
                final parsed = SaleMath.tryParseQuantityMillis(value ?? '');
                final maxStock =
                    SaleMath.tryParseQuantityMillis(product.stockQuantity) ??
                        BigInt.zero;
                if (parsed == null || parsed <= BigInt.zero) {
                  return 'Ingresa una cantidad mayor a 0.';
                }
                if (parsed > maxStock) {
                  return 'Supera el stock disponible (${product.stockQuantity}).';
                }
                return null;
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                final parsed = SaleMath.tryParseQuantityMillis(controller.text);
                Navigator.of(dialogContext).pop(parsed);
              }
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (entered != null && mounted && _pendingSale == null) {
      setState(() {
        _confirmedSale = null;
        _errorMessage = null;
        _cartMillis[product.id] = entered;
      });
      onUpdated?.call();
    }
  }

  void _clearCart() {
    if (_submitting || _pendingSale != null) return;
    setState(() {
      _cartMillis.clear();
      _cartProducts.clear();
      _errorMessage = null;
    });
  }

  List<({Product product, BigInt qtyMillis, BigInt lineCents})>
  _resolveLines() {
    final lines = <({Product product, BigInt qtyMillis, BigInt lineCents})>[];
    for (final entry in _cartMillis.entries) {
      final product = _cartProducts[entry.key];
      if (product == null) continue;
      final priceCents =
          SaleMath.tryParseCents(product.salePrice) ?? BigInt.zero;
      final lineCents = SaleMath.lineTotalCents(
        unitPriceCents: priceCents,
        quantityMillis: entry.value,
      );
      lines.add((
        product: product,
        qtyMillis: entry.value,
        lineCents: lineCents,
      ));
    }
    return lines;
  }

  BigInt _totalCents(
    List<({Product product, BigInt qtyMillis, BigInt lineCents})> lines,
  ) {
    var sum = BigInt.zero;
    for (final line in lines) {
      sum += line.lineCents;
    }
    return sum;
  }

  Future<void> _confirmSale({
    VoidCallback? onSheetUpdate,
    VoidCallback? onConfirmedCloseSheet,
  }) async {
    if (_submitting || _pendingSale != null) return;
    final lines = _resolveLines();
    if (lines.isEmpty || lines.length != _cartMillis.length) return;

    final totalCents = _totalCents(lines);
    String? receivedFormatted;
    if (_paymentMethod == PaymentMethod.cash) {
      final receivedCents = SaleMath.tryParseFlexibleAmountCents(
        _receivedController.text,
      );
      if (receivedCents == null || receivedCents < totalCents) {
        setState(() {
          _errorMessage =
              'El efectivo recibido debe cubrir el total de la venta.';
        });
        onSheetUpdate?.call();
        return;
      }
      receivedFormatted = SaleMath.formatCents(receivedCents);
    }

    final request = SaleCreateRequest(
      items: lines
          .map(
            (line) => SaleItemCreate(
              productId: line.product.id,
              quantity: SaleMath.formatMillisApi(line.qtyMillis),
            ),
          )
          .toList(growable: false),
      expectedTotal: SaleMath.formatCents(totalCents),
      payment: SalePaymentRequest(
        method: _paymentMethod,
        receivedAmount: receivedFormatted,
      ),
    );

    final pending = (key: SaleMath.generateUuidV4(), request: request);
    _beginConfirmation(onSheetUpdate);
    try {
      await _pendingStorage.save(pending);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'No se pudo guardar el intento de venta. Reintenta la confirmación.';
      });
      onSheetUpdate?.call();
      return;
    }
    if (!mounted) return;
    await _sendConfirmation(
      pending,
      onSheetUpdate: onSheetUpdate,
      onConfirmedCloseSheet: onConfirmedCloseSheet,
    );
  }

  void _beginConfirmation(VoidCallback? onSheetUpdate) {
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    onSheetUpdate?.call();
  }

  Future<void> _sendConfirmation(
    PendingSale pending, {
    VoidCallback? onSheetUpdate,
    VoidCallback? onConfirmedCloseSheet,
  }) async {
    try {
      final sale = await ref
          .read(salesRepositoryProvider)
          .confirmSale(
            _businessId,
            idempotencyKey: pending.key,
            request: pending.request,
          );
      if (!mounted) return;
      ref.invalidate(activeProductsSelectorProvider(_businessId));
      ref.invalidate(productsPageProvider);
      ref.invalidate(movementsHistoryProvider);
      ref.invalidate(salesHistoryProvider);
      for (final item in sale.items) {
        ref.invalidate(
          productDetailProvider((
            businessId: _businessId,
            productId: item.productId,
          )),
        );
      }
      await _pendingStorage.clear();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _confirmedSale = sale;
        _cartMillis.clear();
        _cartProducts.clear();
        _receivedController.clear();
        _pendingSale = null;
      });
      onConfirmedCloseSheet?.call();
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isAuthFailure) {
        setState(() {
          _pendingSale = pending;
          _submitting = false;
        });
        await ref
            .read(authControllerProvider.notifier)
            .handleSessionExpired(message: error.userMessage);
        return;
      }
      if (error.isForbidden) {
        ref.invalidate(businessModulesProvider(_businessId));
      }

      final rejected = switch (error.statusCode) {
        400 || 404 || 413 || 415 => true,
        409 => const {
          'INSUFFICIENT_STOCK',
          'SALE_TOTAL_CHANGED',
          'PRODUCT_INACTIVE',
        }.contains(error.code),
        _ => false,
      };
      if (rejected) {
        try {
          await _pendingStorage.clear();
        } catch (_) {
          _showPendingConfirmation(pending, onSheetUpdate);
          return;
        }
        if (!mounted) return;
        if (error.isConflict) {
          ref.invalidate(productsPageProvider);
          ref.invalidate(activeProductsSelectorProvider(_businessId));
        }
        if (error.isConflict || _cartProducts.length < _cartMillis.length) {
          await _refreshCartProducts();
          if (!mounted) return;
        }
        setState(() {
          _pendingSale = null;
          _submitting = false;
          _errorMessage = error.userMessage;
        });
        onSheetUpdate?.call();
      } else {
        _showPendingConfirmation(
          pending,
          onSheetUpdate,
          message: error.isConnectivityIssue ? null : error.userMessage,
        );
      }
    } catch (_) {
      _showPendingConfirmation(pending, onSheetUpdate);
    }
  }

  void _showPendingConfirmation(
    PendingSale pending, VoidCallback? onSheetUpdate, {String? message}
  ) {
    if (!mounted) return;
    setState(() {
      _pendingSale = pending;
      _submitting = false;
      _errorMessage = message;
    });
    onSheetUpdate?.call();
  }

  Widget _buildPendingRecovery({
    VoidCallback? onSheetUpdate,
    VoidCallback? onConfirmedCloseSheet,
  }) {
    final pending = _pendingSale!;
    final total = pending.request.expectedTotal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: AppStateCard(
          icon: Icons.receipt_long_outlined,
          title: 'Confirmación pendiente',
          message: [
            ?_errorMessage,
            'Recupera el folio de la venta por \$$total antes de iniciar otra.',
          ].join(' '),
          action: FilledButton.icon(
            key: const Key('sale_recover_confirmation_button'),
            onPressed: _submitting ? null : () {
              _beginConfirmation(onSheetUpdate);
              _sendConfirmation(
                pending,
                onSheetUpdate: onSheetUpdate,
                onConfirmedCloseSheet: onConfirmedCloseSheet,
              );
            },
            icon: const Icon(Icons.refresh),
            label: Text(_submitting ? 'Consultando venta...' : 'Recuperar folio'),
          ),
        ),
      ),
    );
  }

  Future<void> _refreshCartProducts() async {
    final repository = ref.read(productsRepositoryProvider);
    final results = await Future.wait(
      _cartMillis.keys.map((id) async {
        try {
          return await repository.getProduct(_businessId, id);
        } catch (_) {
          // A failed lookup should not erase an existing cart line.
          return null;
        }
      }),
    );
    if (!mounted) return;
    for (final product in results.nonNulls) {
      _cartProducts[product.id] = product;
    }
  }

  Future<void> _openMobileCartSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final maxHeight = MediaQuery.of(context).size.height * 0.85;
            void refresh() {
              if (context.mounted) setSheetState(() {});
            }

            void close() {
              if (sheetContext.mounted &&
                  ModalRoute.of(sheetContext)?.isCurrent == true) {
                Navigator.of(sheetContext).pop();
              }
            }

            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SafeArea(
                child: _pendingSale != null
                    ? _buildPendingRecovery(
                        onSheetUpdate: refresh,
                        onConfirmedCloseSheet: close,
                      )
                    : _buildCartPanel(
                        context: context,
                        isMobileSheet: true,
                        onRefreshUi: refresh,
                        onCloseSheet: close,
                      ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingPending) return const Center(child: CircularProgressIndicator());
    if (_pendingLoadFailed) {
      return AppStateCard(
        icon: Icons.error_outline,
        title: 'No se pudo revisar la confirmación pendiente',
        message:
            'Verifica el almacenamiento de tu navegador y vuelve a intentar.',
        action: FilledButton(
          onPressed: _loadPendingSale,
          child: const Text('Reintentar'),
        ),
      );
    }
    if (_pendingSale != null) return _buildPendingRecovery();
    final catalog = ref.watch(productsPageProvider(_catalogQuery));
    final lines = _resolveLines();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 860;
        final catalogPane = _buildCatalogPane(
          context: context,
          catalog: catalog,
          isDesktop: isDesktop,
        );

        if (isDesktop) {
          return Row(
            children: [
              Expanded(child: catalogPane),
              Container(
                width: 360,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(left: BorderSide(color: AppColors.border)),
                ),
                child: _buildCartPanel(context: context, isMobileSheet: false),
              ),
            ],
          );
        }

        return Column(
          children: [
            Expanded(child: catalogPane),
            _buildMobileBottomCartBar(
              context: context,
              itemCount: lines.length,
              totalCents: _totalCents(lines),
              onTap: _openMobileCartSheet,
            ),
          ],
        );
      },
    );
  }

  Widget _buildCatalogPane({
    required BuildContext context,
    required AsyncValue<PaginatedList<Product>> catalog,
    required bool isDesktop,
  }) {
    final theme = Theme.of(context);
    final page = catalog.asData?.value;
    return Column(
      children: [
        AppPageHeader(
          title: 'Nueva venta',
          subtitle: 'Busca por nombre o SKU y agrega productos al ticket.',
          trailing: const AppStatusBadge(
            label: 'MXN',
            tone: AppStatusTone.neutral,
          ),
        ),
        if (_confirmedSale != null && !isDesktop)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: _ConfirmedSaleBanner(
              sale: _confirmedSale!,
              onDismiss: () => setState(() => _confirmedSale = null),
            ),
          ),
        AppFilterSurface(
          child: TextField(
            key: const Key('sale_search_field'),
            controller: _searchController,
            maxLength: 180,
            decoration: InputDecoration(
              hintText: 'Buscar por nombre o SKU...',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              counterText: '',
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpiar búsqueda',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _applySearch('');
                      },
                    )
                  : null,
            ),
            onChanged: _applySearch,
          ),
        ),
        Expanded(
          child: catalog.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => AppStateCard(
              icon: Icons.error_outline,
              title: 'No se pudo cargar el catálogo para venta',
              message: error is ApiException
                  ? error.userMessage
                  : 'No se pudieron cargar los productos activos.',
              action: FilledButton.icon(
                key: const Key('sale_retry_catalog_button'),
                onPressed: () =>
                    ref.invalidate(productsPageProvider(_catalogQuery)),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ),
            data: (page) => page.items.isEmpty
                ? AppStateCard(
                    icon: Icons.search_off_outlined,
                    title: _searchQuery.isEmpty
                        ? 'Sin productos en esta página'
                        : 'Sin coincidencias',
                    message: _searchQuery.isEmpty
                        ? 'Busca por nombre o SKU para localizar un producto.'
                        : 'Ningún producto de esta página coincide con tu búsqueda.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    itemCount: page.items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final product = page.items[index];
                      final inCartMillis = _cartMillis[product.id];
                      final stockMillis =
                          SaleMath.tryParseQuantityMillis(
                            product.stockQuantity,
                          ) ??
                          BigInt.zero;
                      final outOfStock = stockMillis <= BigInt.zero;
                      final tone = _stockTone(product, stockMillis);

                      return Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadii.lg),
                          side: BorderSide(
                            color: inCartMillis != null
                                ? AppColors.primary
                                : AppColors.border,
                            width: inCartMillis != null ? 1.5 : 1,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product.name,
                                      style: theme.textTheme.titleSmall,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${product.sku} · ${product.unit.apiValue}',
                                      style: AppTextStyles.mono(
                                        theme.textTheme.bodySmall,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.xs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '\$${product.salePrice}',
                                          style:
                                              AppTextStyles.tabular(
                                                theme.textTheme.titleMedium,
                                              ).copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        AppStatusBadge(
                                          label: outOfStock
                                              ? 'Agotado'
                                              : 'Disp: ${product.stockQuantity} ${product.unit.apiValue}',
                                          tone: tone,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              if (inCartMillis != null)
                                FilledButton.icon(
                                  key: Key('sale_add_product_${product.id}'),
                                  onPressed: (outOfStock || _submitting)
                                      ? null
                                      : () => _addProduct(product),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: Text(
                                    SaleMath.formatMillisDisplay(
                                      inCartMillis,
                                      product.unit,
                                    ),
                                  ),
                                )
                              else
                                FilledButton.tonalIcon(
                                  key: Key('sale_add_product_${product.id}'),
                                  onPressed: (outOfStock || _submitting)
                                      ? null
                                      : () => _addProduct(product),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Agregar'),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
        if (_catalogOffset > 0 || page?.hasMore == true)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _catalogOffset == 0
                    ? null
                    : () => setState(() => _catalogOffset -= _pageSize),
                child: const Text('Anterior'),
              ),
              Text('Página ${_catalogOffset ~/ _pageSize + 1}'),
              TextButton(
                onPressed: page?.hasMore != true
                    ? null
                    : () => setState(() => _catalogOffset += _pageSize),
                child: const Text('Siguiente'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildCartPanel({
    required BuildContext context,
    required bool isMobileSheet,
    VoidCallback? onRefreshUi,
    VoidCallback? onCloseSheet,
  }) {
    final theme = Theme.of(context);
    final lines = _resolveLines();
    final totalCents = _totalCents(lines);
    final totalFormatted = SaleMath.formatCents(totalCents);

    BigInt? changeCents;
    if (_paymentMethod == PaymentMethod.cash) {
      final received =
          SaleMath.tryParseFlexibleAmountCents(_receivedController.text);
      if (received != null && received >= totalCents) {
        changeCents = received - totalCents;
      }
    }

    final missingProducts = lines.length < _cartMillis.length;
    final canConfirm = !_submitting && !missingProducts &&
        lines.isNotEmpty &&
        (_paymentMethod != PaymentMethod.cash || changeCents != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ticket actual', style: theme.textTheme.titleMedium),
                    Text(
                      '${lines.length} ${lines.length == 1 ? 'partida' : 'partidas'} · MXN',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_cartMillis.isNotEmpty && !_submitting)
                TextButton(
                  key: const Key('sale_clear_cart_button'),
                  onPressed: () {
                    _clearCart();
                    onRefreshUi?.call();
                  },
                  child: const Text('Vaciar'),
                ),
              if (isMobileSheet && onCloseSheet != null)
                IconButton(
                  tooltip: 'Cerrar carrito',
                  icon: const Icon(Icons.close),
                  onPressed: onCloseSheet,
                ),
            ],
          ),
        ),
        if (missingProducts) ...[
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text('Faltan productos del ticket. Actualiza el catálogo o vacía el carrito para corregirlo.'),
          ),
          TextButton(
            onPressed: _submitting ? null : () async {
              await _refreshCartProducts();
              if (!mounted) return;
              setState(() {});
              onRefreshUi?.call();
            },
            child: const Text('Actualizar productos del ticket'),
          ),
        ],
        const Divider(),
        Expanded(
          child: _confirmedSale != null
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: _ConfirmedSaleBanner(
                    sale: _confirmedSale!,
                    onDismiss: () {
                      setState(() => _confirmedSale = null);
                      onRefreshUi?.call();
                    },
                  ),
                )
              : lines.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.shopping_cart_outlined,
                              size: 36,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Agrega productos del catálogo para iniciar el cobro.',
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: lines.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, index) {
                        final line = lines[index];
                        final product = line.product;
                        final step = _stepForUnit(product.unit);
                        return Container(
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
                                      product.name,
                                      style: theme.textTheme.titleSmall,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Text(
                                    '\$${SaleMath.formatCents(line.lineCents)}',
                                    style: AppTextStyles.tabular(
                                      theme.textTheme.titleSmall,
                                    ).copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '\$${product.salePrice} / ${product.unit.apiValue}',
                                style: AppTextStyles.tabular(
                                  theme.textTheme.bodySmall,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  IconButton(
                                    key: Key('sale_dec_${product.id}'),
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Reducir cantidad',
                                    onPressed: _submitting
                                        ? null
                                        : () {
                                            _adjustQuantity(product, -step);
                                            onRefreshUi?.call();
                                          },
                                    icon: const Icon(Icons.remove_circle_outline),
                                  ),
                                  InkWell(
                                    key: Key('sale_qty_${product.id}'),
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.sm),
                                    onTap: _submitting
                                        ? null
                                        : () => _editQuantityDialog(
                                              product,
                                              onUpdated: onRefreshUi,
                                            ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surface,
                                        borderRadius:
                                            BorderRadius.circular(AppRadii.sm),
                                        border: Border.all(
                                          color: AppColors.borderStrong,
                                        ),
                                      ),
                                      child: Text(
                                        SaleMath.formatMillisDisplay(
                                          line.qtyMillis,
                                          product.unit,
                                        ),
                                        style: AppTextStyles.tabular(
                                          theme.textTheme.labelLarge,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: Key('sale_inc_${product.id}'),
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Aumentar cantidad',
                                    onPressed: _submitting
                                        ? null
                                        : () {
                                            _adjustQuantity(product, step);
                                            onRefreshUi?.call();
                                          },
                                    icon: const Icon(Icons.add_circle_outline),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Disp: ${product.stockQuantity}',
                                    style: AppTextStyles.tabular(
                                      theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppColors.surfaceSubtle,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                AppErrorBanner(
                  key: const Key('sale_error_banner'),
                  message: _errorMessage!,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              SegmentedButton<PaymentMethod>(
                key: const Key('sale_payment_method_selector'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<PaymentMethod>(
                    value: PaymentMethod.cash,
                    icon: Icon(Icons.payments_outlined, size: 16),
                    label: Text('Efectivo'),
                  ),
                  ButtonSegment<PaymentMethod>(
                    value: PaymentMethod.card,
                    icon: Icon(Icons.credit_card_outlined, size: 16),
                    label: Text('Tarjeta'),
                  ),
                  ButtonSegment<PaymentMethod>(
                    value: PaymentMethod.transfer,
                    icon: Icon(Icons.account_balance_outlined, size: 16),
                    label: Text('Transf.'),
                  ),
                ],
                selected: {_paymentMethod},
                onSelectionChanged: _submitting
                    ? null
                    : (selection) {
                        setState(() {
                          _paymentMethod = selection.first;
                          _errorMessage = null;
                        });
                        onRefreshUi?.call();
                      },
              ),
              if (_paymentMethod == PaymentMethod.cash) ...[
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('sale_received_amount_field'),
                        controller: _receivedController,
                        enabled: !_submitting,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Recibido (MXN)',
                          isDense: true,
                        ),
                        onChanged: (_) {
                          setState(() {
                            _errorMessage = null;
                          });
                          onRefreshUi?.call();
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      key: const Key('sale_change_display'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: changeCents != null
                            ? AppColors.successContainer
                            : AppColors.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Cambio',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: changeCents != null
                                  ? AppColors.success
                                  : AppColors.error,
                            ),
                          ),
                          Text(
                            changeCents != null
                                ? '\$${SaleMath.formatCents(changeCents)}'
                                : 'Insuficiente',
                            style: AppTextStyles.tabular(
                              TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: changeCents != null
                                    ? AppColors.success
                                    : AppColors.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text('Total a cobrar', style: theme.textTheme.titleSmall),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        '\$$totalFormatted',
                        key: const Key('sale_total_amount'),
                        style: AppTextStyles.tabular(
                          theme.textTheme.headlineSmall,
                        ).copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                key: const Key('sale_confirm_button'),
                onPressed: canConfirm
                    ? () => _confirmSale(
                          onSheetUpdate: onRefreshUi,
                          onConfirmedCloseSheet: onCloseSheet,
                        )
                    : null,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  _submitting
                      ? 'Confirmando venta...'
                      : 'Confirmar venta · \$$totalFormatted',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileBottomCartBar({
    required BuildContext context,
    required int itemCount,
    required BigInt totalCents,
    required VoidCallback onTap,
  }) {
    final totalFormatted = SaleMath.formatCents(totalCents);
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: FilledButton(
        key: const Key('sale_mobile_cart_bar'),
        onPressed: onTap,
        child: Row(
          children: [
            const Icon(Icons.shopping_cart_outlined, size: 18),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Text(
                '$itemCount',
                style: AppTextStyles.tabular(
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(
              child: Text(
                'Ver carrito y cobrar',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '\$$totalFormatted',
              style: AppTextStyles.tabular(
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.expand_less, size: 20),
          ],
        ),
      ),
    );
  }

  AppStatusTone _stockTone(Product product, BigInt stockMillis) {
    if (stockMillis <= BigInt.zero) return AppStatusTone.error;
    final minMillis =
        SaleMath.tryParseQuantityMillis(product.minStock) ?? BigInt.zero;
    if (stockMillis <= minMillis) return AppStatusTone.warning;
    return AppStatusTone.success;
  }
}

class _ConfirmedSaleBanner extends StatelessWidget {
  const _ConfirmedSaleBanner({
    required this.sale,
    required this.onDismiss,
  });

  final Sale sale;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('sale_confirmed_card'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.successContainer,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: AppColors.success,
                size: 22,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Venta confirmada',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.success,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar',
                visualDensity: VisualDensity.compact,
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 18, color: AppColors.success),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SelectableText(
            'Folio: ${sale.folio}',
            key: const Key('sale_confirmed_folio'),
            style: AppTextStyles.mono(theme.textTheme.titleSmall).copyWith(
              color: AppColors.success,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Total: \$${sale.total} ${sale.currency} · ${sale.payment.method.label}'
            '${sale.payment.changeAmount != null ? ' · Cambio: \$${sale.payment.changeAmount}' : ''}',
            style: AppTextStyles.tabular(theme.textTheme.bodySmall).copyWith(
              color: AppColors.success,
            ),
          ),
        ],
      ),
    );
  }
}
