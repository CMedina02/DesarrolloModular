import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/models/product.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/products/application/products_providers.dart';

/// Product detail dialog fetching `GET /businesses/{business_id}/inventory/products/{id}`.
class ProductDetailDialog extends ConsumerWidget {
  const ProductDetailDialog({
    super.key,
    required this.businessId,
    required this.productId,
    required this.canWrite,
    this.onEdit,
    this.onDeactivate,
  });

  final String businessId;
  final String productId;
  final bool canWrite;
  final ValueChanged<Product>? onEdit;
  final ValueChanged<Product>? onDeactivate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(
      productDetailProvider((businessId: businessId, productId: productId)),
    );

    return AlertDialog(
      title: const Text('Detalle de producto'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: detailAsync.when(
          loading: () => const SizedBox(
            height: 100,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => AppErrorBanner(
            message: error is ApiException
                ? error.userMessage
                : 'No se pudo cargar el detalle del producto.',
          ),
          data: (product) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    AppStatusBadge(
                      label: product.isActive ? 'Activo' : 'Inactivo',
                      tone: product.isActive
                          ? AppStatusTone.success
                          : AppStatusTone.neutral,
                      icon: product.isActive
                          ? Icons.check_circle_outline
                          : Icons.block,
                    ),
                    AppStatusBadge(
                      label: product.unit.apiValue,
                      tone: AppStatusTone.info,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                const SizedBox(height: AppSpacing.md),
                _DetailRow(label: 'Nombre', value: product.name),
                _DetailRow(label: 'SKU', value: product.sku, isMono: true),
                _DetailRow(label: 'Unidad', value: product.unit.apiValue),
                _DetailRow(
                  label: 'Precio costo',
                  value: product.costPrice,
                  isTabular: true,
                ),
                _DetailRow(
                  label: 'Precio venta',
                  value: product.salePrice,
                  isTabular: true,
                ),
                _DetailRow(
                  label: 'Stock mínimo',
                  value: product.minStock,
                  isTabular: true,
                ),
                _DetailRow(
                  label: 'Existencia actual',
                  value: product.stockQuantity,
                  isTabular: true,
                ),
                _DetailRow(
                  label: 'Categoría ID',
                  value: product.categoryId,
                  isMono: true,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (canWrite && detailAsync.asData?.value != null) ...[
          if (detailAsync.asData!.value.isActive && onDeactivate != null)
            TextButton(
              key: const Key('detail_deactivate_product_button'),
              onPressed: () {
                final product = detailAsync.asData!.value;
                Navigator.of(context).pop();
                onDeactivate!(product);
              },
              child: const Text('Desactivar'),
            ),
          if (onEdit != null)
            OutlinedButton(
              key: const Key('detail_edit_product_button'),
              onPressed: () {
                final product = detailAsync.asData!.value;
                Navigator.of(context).pop();
                onEdit!(product);
              },
              child: const Text('Editar'),
            ),
        ],
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.isTabular = false,
    this.isMono = false,
  });

  final String label;
  final String value;
  final bool isTabular;
  final bool isMono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    var valueStyle = theme.textTheme.bodyMedium;
    if (isMono) {
      valueStyle = AppTextStyles.mono(valueStyle);
    } else if (isTabular) {
      valueStyle = AppTextStyles.tabular(valueStyle)?.copyWith(
        fontWeight: FontWeight.w600,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(value, style: valueStyle),
        ],
      ),
    );
  }
}
