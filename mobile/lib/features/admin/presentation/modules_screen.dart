import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';

/// Module activation screen for `PLATFORM_ADMIN`.
class ModulesScreen extends ConsumerStatefulWidget {
  const ModulesScreen({super.key});

  @override
  ConsumerState<ModulesScreen> createState() => _ModulesScreenState();
}

class _ModulesScreenState extends ConsumerState<ModulesScreen> {
  bool _updating = false;
  String? _actionError;

  Future<void> _toggleModule(
    String businessId,
    ModuleKey moduleKey,
    bool enabled,
  ) async {
    if (_updating) return;
    setState(() {
      _updating = true;
      _actionError = null;
    });

    try {
      await ref.read(adminRepositoryProvider).setModuleEnabled(
            businessId,
            moduleKey: moduleKey,
            enabled: enabled,
          );
      ref.invalidate(businessModulesProvider(businessId));
    } on ApiException catch (e) {
      if (e.isAuthFailure) {
        await ref
            .read(authControllerProvider.notifier)
            .handleSessionExpired(message: e.userMessage);
        return;
      }
      if (mounted) {
        setState(() => _actionError = e.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _actionError = 'No se pudo actualizar el estado del módulo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _updating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final businessesAsync = ref.watch(businessesProvider);
    final theme = Theme.of(context);

    return businessesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => AppStateCard(
        icon: Icons.error_outline,
        iconColor: theme.colorScheme.error,
        title: 'No se pudieron cargar las empresas',
        message: error is ApiException
            ? error.userMessage
            : 'No se pudieron cargar las empresas.',
        action: FilledButton.icon(
          onPressed: () => ref.invalidate(businessesProvider),
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      ),
      data: (page) {
        if (page.items.isEmpty) {
          return const AppStateCard(
            icon: Icons.extension_outlined,
            title: 'Sin empresas',
            message: 'Registra una empresa para administrar sus módulos.',
          );
        }

        final selectedId = ref.watch(selectedBusinessIdProvider);
        final activeBusinessId = page.items.any((b) => b.id == selectedId)
            ? selectedId!
            : page.items.first.id;
        final modulesAsync =
            ref.watch(businessModulesProvider(activeBusinessId));

        return Column(
          children: [
            const AppPageHeader(
              title: 'Módulos por empresa',
              subtitle: 'Activa o desactiva módulos conservando los datos históricos.',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xl,
                ),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: DropdownButtonFormField<String>(
                        key: const Key('modules_business_selector'),
                        initialValue: activeBusinessId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Empresa seleccionada',
                        ),
                        items: page.items
                            .map(
                              (b) => DropdownMenuItem<String>(
                                value: b.id,
                                child: Text(
                                  '${b.name}${b.isActive ? '' : ' (Inactiva)'}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _actionError = null);
                            ref
                                .read(selectedBusinessIdProvider.notifier)
                                .select(value);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (_actionError != null) ...[
                    AppErrorBanner(
                      message: _actionError!,
                      onDismiss: () => setState(() => _actionError = null),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  modulesAsync.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.xxl),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (error, _) => AppStateCard(
                      icon: Icons.error_outline,
                      iconColor: theme.colorScheme.error,
                      title: 'Error al consultar módulos',
                      message: error is ApiException
                          ? error.userMessage
                          : 'No se pudo consultar el estado de módulos.',
                      action: FilledButton.icon(
                        onPressed: () => ref.invalidate(
                          businessModulesProvider(activeBusinessId),
                        ),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    ),
                    data: (modules) {
                      final inventory = modules
                          .where((m) => m.key == ModuleKey.inventory)
                          .firstOrNull;
                      final inventoryEnabled = inventory?.enabled ?? false;
                      final sales = modules
                          .where((m) => m.key == ModuleKey.sales)
                          .firstOrNull;
                      final salesEnabled = sales?.enabled ?? false;

                      return Column(
                        children: [
                          Card(
                            child: SwitchListTile(
                              key: const Key('inventory_module_switch'),
                              secondary: AppBrandMark(
                                size: 40,
                                icon: Icons.inventory_2_outlined,
                                backgroundColor: inventoryEnabled
                                    ? AppColors.successContainer
                                    : AppColors.surfaceSubtle,
                                foregroundColor: inventoryEnabled
                                    ? AppColors.success
                                    : AppColors.textSecondary,
                              ),
                              title: Text(
                                'Inventario Comercial 1.0 (inventory)',
                                style: theme.textTheme.titleMedium,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  inventoryEnabled
                                      ? 'Habilitado. Deshabilitar conserva catálogo, existencias e historial.'
                                      : 'Deshabilitado por defecto. Habilítalo para permitir el acceso de la empresa.',
                                ),
                              ),
                              value: inventoryEnabled,
                              onChanged: _updating
                                  ? null
                                  : (nextValue) => _toggleModule(
                                        activeBusinessId,
                                        ModuleKey.inventory,
                                        nextValue,
                                      ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Card(
                            child: SwitchListTile(
                              key: const Key('sales_module_switch'),
                              secondary: AppBrandMark(
                                size: 40,
                                icon: Icons.point_of_sale_outlined,
                                backgroundColor: salesEnabled
                                    ? AppColors.successContainer
                                    : AppColors.surfaceSubtle,
                                foregroundColor: salesEnabled
                                    ? AppColors.success
                                    : AppColors.textSecondary,
                              ),
                              title: Text(
                                'Ventas POS (sales)',
                                style: theme.textTheme.titleMedium,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  salesEnabled
                                      ? 'Habilitado. Confirmar ventas requiere también Inventario activo.'
                                      : 'Deshabilitado por defecto. Habilítalo para operar caja y consultar ventas.',
                                ),
                              ),
                              value: salesEnabled,
                              onChanged: _updating
                                  ? null
                                  : (nextValue) => _toggleModule(
                                        activeBusinessId,
                                        ModuleKey.sales,
                                        nextValue,
                                      ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
