import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/models/category.dart';
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/models/product.dart';
import 'package:inventario_comercial/core/models/user.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/categories/application/categories_providers.dart';
import 'package:inventario_comercial/features/products/application/products_providers.dart';
import 'package:inventario_comercial/features/products/presentation/product_detail_dialog.dart';
import 'package:inventario_comercial/features/products/presentation/product_form_dialog.dart';
import 'package:inventario_comercial/features/products/presentation/products_skeleton.dart';

/// Product catalog screen with filters, pagination, skeleton loading, and CRUD
/// for `ADMIN` (read-only active catalog for `EMPLOYEE`).
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({
    super.key,
    required this.currentUser,
    this.initialCategory,
  });

  final User currentUser;
  final Category? initialCategory;

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  static const int _pageSize = 25;

  Category? _selectedCategory;
  bool? _selectedIsActive;
  bool _lowStockOnly = false;
  int _offset = 0;
  String? _actionError;

  bool get _canWrite => widget.currentUser.role == UserRole.admin;
  String get _businessId => widget.currentUser.businessId!;

  ProductsPageQuery get _currentQuery => ProductsPageQuery(
        businessId: _businessId,
        limit: _pageSize,
        offset: _offset,
        categoryId: _selectedCategory?.id,
        isActive: _canWrite ? _selectedIsActive : true,
        lowStock: _lowStockOnly,
      );

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory;
  }

  void _refreshCatalog({String? productId}) {
    ref.invalidate(productsPageProvider(_currentQuery));
    ref.invalidate(activeProductsSelectorProvider(_businessId));
    if (productId != null) {
      ref.invalidate(
        productDetailProvider((businessId: _businessId, productId: productId)),
      );
    }
  }

  Future<void> _openForm({Product? existing}) async {
    setState(() => _actionError = null);
    final saved = await showDialog<Product>(
      context: context,
      builder: (_) => ProductFormDialog(
        businessId: _businessId,
        existing: existing,
      ),
    );
    if (saved != null) {
      _refreshCatalog(productId: saved.id);
    }
  }

  Future<void> _deactivate(Product product) async {
    setState(() => _actionError = null);

    try {
      await ref
          .read(productsRepositoryProvider)
          .deactivateProduct(_businessId, product.id);
      _refreshCatalog(productId: product.id);
    } on ApiException catch (e) {
      if (e.isAuthFailure) {
        await ref
            .read(authControllerProvider.notifier)
            .handleSessionExpired(message: e.userMessage);
        return;
      }
      if (e.isForbidden) {
        ref.invalidate(businessModulesProvider(_businessId));
      }
      if (mounted) {
        setState(() => _actionError = e.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'No se pudo desactivar el producto.');
      }
    }
  }

  Future<void> _openDetail(Product product) async {
    await showDialog<void>(
      context: context,
      builder: (_) => ProductDetailDialog(
        businessId: _businessId,
        productId: product.id,
        canWrite: _canWrite,
        onEdit: (p) => _openForm(existing: p),
        onDeactivate: _deactivate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageAsync = ref.watch(productsPageProvider(_currentQuery));
    final loadedCategories = ref.watch(categorySelectorListProvider(_businessId)).value ?? const <Category>[];
    final selectedCategory = _selectedCategory;
    final categories = [
      ...loadedCategories,
      if (selectedCategory != null && !loadedCategories.any((category) => category.id == selectedCategory.id))
        selectedCategory,
    ];
    final theme = Theme.of(context);

    return Scaffold(
      floatingActionButton: _canWrite
          ? FloatingActionButton.extended(
              key: const Key('create_product_fab'),
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo producto'),
            )
          : null,
      body: Column(
        children: [
          AppPageHeader(
            title: 'Catálogo de productos',
            subtitle: _canWrite
                ? 'Gestiona precios, stock mínimo y estado de tu inventario.'
                : 'Consulta de productos activos de tu empresa.',
          ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: AppErrorBanner(
                key: const Key('product_action_error'),
                message: _actionError!,
                onDismiss: () => setState(() => _actionError = null),
              ),
            ),
          AppFilterSurface(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 460;
                final dropdownWidth = narrow ? constraints.maxWidth : 210.0;
                final statusWidth = narrow ? constraints.maxWidth : 170.0;

                return Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: dropdownWidth,
                      child: DropdownButtonFormField<String?>(
                        key: const Key('products_category_filter'),
                        initialValue: selectedCategory?.id,
                        isExpanded: true,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Categoría',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Todas'),
                          ),
                          ...categories.map(
                            (c) => DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          final category = value == null ? null : categories.firstWhere((item) => item.id == value);
                          setState(() {
                            _selectedCategory = category;
                            _offset = 0;
                          });
                        },
                      ),
                    ),
                    if (_canWrite)
                      SizedBox(
                        width: statusWidth,
                        child: DropdownButtonFormField<bool?>(
                          key: const Key('products_status_filter'),
                          initialValue: _selectedIsActive,
                          isExpanded: true,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: 'Estado',
                          ),
                          items: const [
                            DropdownMenuItem<bool?>(
                              value: null,
                              child: Text('Todos'),
                            ),
                            DropdownMenuItem<bool?>(
                              value: true,
                              child: Text('Activos'),
                            ),
                            DropdownMenuItem<bool?>(
                              value: false,
                              child: Text('Inactivos'),
                            ),
                          ],
                          onChanged: (value) {
                            setState(() {
                              _selectedIsActive = value;
                              _offset = 0;
                            });
                          },
                        ),
                      ),
                    FilterChip(
                      key: const Key('products_low_stock_filter'),
                      avatar: const Icon(Icons.warning_amber_outlined, size: 16),
                      label: const Text('Stock bajo'),
                      selected: _lowStockOnly,
                      onSelected: (selected) {
                        setState(() {
                          _lowStockOnly = selected;
                          _offset = 0;
                        });
                      },
                    ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: pageAsync.when(
              loading: () => const ProductsLoadingSkeleton(),
              error: (error, _) {
                final message = error is ApiException
                    ? error.userMessage
                    : 'No se pudo cargar el catálogo de productos.';
                return AppStateCard(
                  icon: Icons.error_outline,
                  iconColor: theme.colorScheme.error,
                  title: 'No se pudo cargar el catálogo',
                  message: message,
                  action: FilledButton.icon(
                    key: const Key('products_retry_button'),
                    onPressed: _refreshCatalog,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                );
              },
              data: (page) {
                if (page.items.isEmpty && _offset == 0) {
                  return const AppStateCard(
                    icon: Icons.inventory_2_outlined,
                    title: 'Sin resultados',
                    message: 'No hay productos que coincidan con los filtros.',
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
                          88,
                        ),
                        itemCount: page.items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final product = page.items[index];
                          final stockTone = _stockTone(product);
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(AppRadii.lg),
                              onTap: () => _openDetail(product),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.lg),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                product.name,
                                                style:
                                                    theme.textTheme.titleMedium,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'SKU: ${product.sku} · ${product.unit.apiValue}',
                                                style: AppTextStyles.mono(
                                                  theme.textTheme.bodySmall,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.md),
                                        Text(
                                          '\$${product.salePrice}',
                                          style: AppTextStyles.tabular(
                                            theme.textTheme.titleMedium,
                                          ).copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.md),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Wrap(
                                            spacing: AppSpacing.sm,
                                            runSpacing: AppSpacing.xs,
                                            children: [
                                              AppStatusBadge(
                                                label:
                                                    'Stock: ${product.stockQuantity} ${product.unit.apiValue}',
                                                tone: stockTone,
                                                icon: _stockIcon(stockTone),
                                              ),
                                              if (!product.isActive)
                                                const AppStatusBadge(
                                                  label: 'Inactivo',
                                                  tone: AppStatusTone.neutral,
                                                  icon: Icons.block,
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (_canWrite) ...[
                                          IconButton(
                                            key: Key(
                                              'edit_product_${product.id}',
                                            ),
                                            tooltip: 'Editar producto',
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                            ),
                                            onPressed: () =>
                                                _openForm(existing: product),
                                          ),
                                          if (product.isActive)
                                            IconButton(
                                              key: Key(
                                                'deactivate_product_${product.id}',
                                              ),
                                              tooltip: 'Desactivar producto',
                                              icon: const Icon(
                                                Icons.visibility_off_outlined,
                                              ),
                                              onPressed: () =>
                                                  _deactivate(product),
                                            ),
                                        ] else
                                          const Icon(
                                            Icons.chevron_right,
                                            color: AppColors.textMuted,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_offset > 0 || page.hasMore)
                      AppPaginationBar(
                        offset: _offset,
                        hasMore: page.hasMore,
                        prevKey: const Key('products_prev_page'),
                        nextKey: const Key('products_next_page'),
                        onPrevious: _offset > 0
                            ? () => setState(
                                  () => _offset = (_offset - _pageSize)
                                      .clamp(0, _offset),
                                )
                            : null,
                        onNext: page.hasMore
                            ? () => setState(() => _offset += _pageSize)
                            : null,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  AppStatusTone _stockTone(Product product) {
    if (!product.isActive) return AppStatusTone.neutral;
    final stock = double.tryParse(product.stockQuantity) ?? 0;
    final minStock = double.tryParse(product.minStock) ?? 0;
    if (stock <= 0) return AppStatusTone.error;
    if (stock <= minStock) return AppStatusTone.warning;
    return AppStatusTone.success;
  }

  IconData _stockIcon(AppStatusTone tone) {
    switch (tone) {
      case AppStatusTone.success:
        return Icons.check_circle_outline;
      case AppStatusTone.warning:
        return Icons.warning_amber_outlined;
      case AppStatusTone.error:
        return Icons.error_outline;
      case AppStatusTone.neutral:
      case AppStatusTone.info:
        return Icons.inventory_2_outlined;
    }
  }
}
