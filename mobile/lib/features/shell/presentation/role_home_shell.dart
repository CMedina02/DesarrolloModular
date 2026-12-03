import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/models/category.dart';
import 'package:inventario_comercial/core/models/enums.dart';
import 'package:inventario_comercial/core/models/user.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/admin/application/admin_providers.dart';
import 'package:inventario_comercial/features/admin/presentation/businesses_screen.dart';
import 'package:inventario_comercial/features/admin/presentation/modules_screen.dart';
import 'package:inventario_comercial/features/admin/presentation/users_screen.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/auth/presentation/password_dialog.dart';
import 'package:inventario_comercial/features/categories/presentation/categories_screen.dart';
import 'package:inventario_comercial/features/movements/presentation/movements_history_screen.dart';
import 'package:inventario_comercial/features/movements/presentation/movements_screen.dart';
import 'package:inventario_comercial/features/products/presentation/products_screen.dart';
import 'package:inventario_comercial/features/sales/presentation/new_sale_screen.dart';
import 'package:inventario_comercial/features/sales/presentation/sales_history_screen.dart';
import 'package:inventario_comercial/features/shell/presentation/role_navigation.dart';

/// Authenticated shell displaying only the destinations permitted for [user.role].
///
/// Adapts across three breakpoints:
/// - `>= 960px`: 20%-graphite grouped desktop sidebar.
/// - `720px..959px`: 20%-graphite compact [NavigationRail].
/// - `< 720px`: Material 3 [NavigationBar] (capped at 4 items with a "Más"
///   bottom sheet when a role has more than 4 destinations).
class RoleHomeShell extends ConsumerStatefulWidget {
  const RoleHomeShell({super.key, required this.user});

  final User user;

  @override
  ConsumerState<RoleHomeShell> createState() => _RoleHomeShellState();
}

class _RoleHomeShellState extends ConsumerState<RoleHomeShell> {
  static const int _maxMobileDirectItems = 3;

  AppDestinationId? _selectedDestination;
  Category? _catalogCategory;
  Timer? _accessRefreshTimer;

  @override
  void initState() {
    super.initState();
    _scheduleAccessRefresh();
  }

  @override
  void didUpdateWidget(covariant RoleHomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.role != widget.user.role) _scheduleAccessRefresh();
  }

  void _scheduleAccessRefresh() {
    _accessRefreshTimer?.cancel();
    if (widget.user.role == UserRole.employee) {
      _accessRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(ref.read(authControllerProvider.notifier).refreshProfile());
      });
    }
  }

  @override
  void dispose() {
    _accessRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _signOut() async {
    final navigator = Navigator.of(context);
    await ref.read(authControllerProvider.notifier).logout();
    navigator.popUntil((route) => route.isFirst);
  }

  bool _isInventoryDestination(AppDestinationId id) {
    return id == AppDestinationId.products ||
        id == AppDestinationId.categories ||
        id == AppDestinationId.movements ||
        id == AppDestinationId.history;
  }

  void _selectDestination(AppDestinationId id) {
    setState(() {
      if (id == AppDestinationId.products && _selectedDestination != id) {
        _catalogCategory = null;
      }
      _selectedDestination = id;
    });
  }

  void _openCategory(Category category) {
    setState(() {
      _catalogCategory = category;
      _selectedDestination = AppDestinationId.products;
    });
  }

  Widget _buildBody(AppDestination current) {
    switch (current.id) {
      case AppDestinationId.businesses:
        return const BusinessesScreen();
      case AppDestinationId.users:
      case AppDestinationId.employees:
        return UsersScreen(currentUser: widget.user);
      case AppDestinationId.modules:
        return const ModulesScreen();
      case AppDestinationId.profile:
        return _ProfileView(user: widget.user, onSignOut: _signOut);
      case AppDestinationId.categories:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _InventoryModuleGate(
          businessId: businessId,
          child: CategoriesScreen(currentUser: widget.user, onOpenCategory: _openCategory),
        );
      case AppDestinationId.products:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _InventoryModuleGate(
          businessId: businessId,
          child: ProductsScreen(currentUser: widget.user, initialCategory: _catalogCategory),
        );
      case AppDestinationId.newSale:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _SalesModuleGate(
          businessId: businessId,
          requireInventory: true,
          child: NewSaleScreen(currentUser: widget.user),
        );
      case AppDestinationId.salesHistory:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _SalesModuleGate(
          businessId: businessId,
          requireInventory: false,
          child: SalesHistoryScreen(currentUser: widget.user),
        );
      case AppDestinationId.movements:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _InventoryModuleGate(
          businessId: businessId,
          child: MovementsScreen(currentUser: widget.user),
        );
      case AppDestinationId.history:
        final businessId = widget.user.businessId;
        if (businessId == null) {
          return const Center(
            child: Text('Tu cuenta no tiene una empresa asociada.'),
          );
        }
        return _InventoryModuleGate(
          businessId: businessId,
          child: MovementsHistoryScreen(currentUser: widget.user),
        );
    }
  }

  Future<void> _openMobileOverflowMenu(
    List<AppDestination> destinations,
    int currentIndex,
  ) async {
    final overflow = destinations.sublist(_maxMobileDirectItems);
    final chosenDestination = await showModalBottomSheet<AppDestinationId>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Más secciones',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                ...List.generate(overflow.length, (offset) {
                  final index = _maxMobileDirectItems + offset;
                  final destination = overflow[offset];
                  final selected = index == currentIndex;
                  return ListTile(
                    key: Key('shell_more_item_${destination.id.name}'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                    selected: selected,
                    selectedTileColor: AppColors.primaryContainer,
                    selectedColor: AppColors.primaryDark,
                    leading: Icon(
                      selected ? destination.selectedIcon : destination.icon,
                    ),
                    title: Text(
                      destination.label,
                      style: TextStyle(
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(Icons.check, size: 18)
                        : const Icon(Icons.chevron_right, size: 18),
                    onTap: () => Navigator.of(sheetContext).pop(destination.id),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );

    if (chosenDestination != null && mounted) {
      _selectDestination(chosenDestination);
    }
  }

  @override
  Widget build(BuildContext context) {
    final destinations = destinationsForRole(
      widget.user.role,
      employeeAccess: widget.user.employeeAccess,
    );
    final selectedIndex = destinations.indexWhere((item) => item.id == _selectedDestination);
    final safeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    final current = destinations[safeIndex];

    final businessId = widget.user.businessId;
    final inventoryStatusAsync = businessId != null
        ? ref.watch(isInventoryEnabledProvider(businessId))
        : null;

    final body = _buildBody(current);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final useDesktopSidebar = width >= 960;
        final useRail = width >= 720 && !useDesktopSidebar && destinations.length > 1;
        final isNarrow = width < 720;

        final businessName = widget.user.businessName;
        final appBar = AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!useDesktopSidebar && businessName != null)
                Text(businessName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium),
              Text(current.label, key: const Key('shell_section_title'),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
          actions: [
            if (!isNarrow &&
                inventoryStatusAsync != null &&
                _isInventoryDestination(current.id))
              inventoryStatusAsync.maybeWhen(
                data: (enabled) => Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: Center(
                    child: AppStatusBadge(
                      key: const Key('inventory_status_chip'),
                      label: enabled
                          ? 'Inventario: Activo'
                          : 'Inventario: Deshabilitado',
                      tone: enabled
                          ? AppStatusTone.success
                          : AppStatusTone.warning,
                      icon: enabled
                          ? Icons.check_circle_outline
                          : Icons.lock_outline,
                    ),
                  ),
                ),
                orElse: () => const SizedBox.shrink(),
              ),
            IconButton(
              key: const Key('shell_logout_button'),
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout),
              onPressed: _signOut,
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        );

        Widget content;
        if (useDesktopSidebar) {
          content = Row(
            children: [
              _DesktopSidebar(
                user: widget.user,
                destinations: destinations,
                selectedIndex: safeIndex,
                onSelected: (index) => _selectDestination(destinations[index].id),
              ),
              Expanded(child: body),
            ],
          );
        } else if (useRail) {
          content = Row(
            children: [
              LayoutBuilder(
                builder: (context, railConstraints) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: railConstraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: NavigationRail(
                          selectedIndex: safeIndex,
                          labelType: NavigationRailLabelType.all,
                          onDestinationSelected: (index) {
                            _selectDestination(destinations[index].id);
                          },
                          leading: const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppSpacing.sm,
                            ),
                            child: AppBrandMark(
                              size: 32,
                              icon: Icons.storefront_outlined,
                            ),
                          ),
                          destinations: destinations
                              .map(
                                (d) => NavigationRailDestination(
                                  icon: Icon(d.icon),
                                  selectedIcon: Icon(d.selectedIcon),
                                  label: Text(d.label, key: Key('shell_nav_${d.id.name}')),
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ),
                    ),
                  );
                },
              ),
              Expanded(child: body),
            ],
          );
        } else {
          content = body;
        }

        return Scaffold(
          appBar: appBar,
          body: content,
          bottomNavigationBar: isNarrow && destinations.length > 1
              ? _buildMobileBottomBar(destinations, safeIndex)
              : null,
        );
      },
    );
  }

  Widget _buildMobileBottomBar(
    List<AppDestination> destinations,
    int safeIndex,
  ) {
    final needsOverflow = destinations.length > 4;
    if (!needsOverflow) {
      return DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: safeIndex,
          onDestinationSelected: (index) {
            _selectDestination(destinations[index].id);
          },
          destinations: destinations
              .map(
                (d) => NavigationDestination(
                  key: Key('shell_nav_${d.id.name}'),
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
              )
              .toList(growable: false),
        ),
      );
    }

    final primary = destinations.take(_maxMobileDirectItems).toList();
    final barSelectedIndex =
        safeIndex < _maxMobileDirectItems ? safeIndex : _maxMobileDirectItems;

    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: NavigationBar(
        selectedIndex: barSelectedIndex,
        onDestinationSelected: (index) {
          if (index == _maxMobileDirectItems) {
            _openMobileOverflowMenu(destinations, safeIndex);
          } else {
            _selectDestination(destinations[index].id);
          }
        },
        destinations: [
          ...primary.map(
            (d) => NavigationDestination(
              key: Key('shell_nav_${d.id.name}'),
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selectedIcon),
              label: d.label,
            ),
          ),
          const NavigationDestination(
            key: Key('shell_more_nav_button'),
            icon: Icon(Icons.menu),
            selectedIcon: Icon(Icons.menu_open),
            label: 'Más',
          ),
        ],
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.user,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final User user;
  final List<AppDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final grouped = <AppDestinationGroup, List<(int, AppDestination)>>{};
    for (var i = 0; i < destinations.length; i++) {
      final dest = destinations[i];
      grouped.putIfAbsent(dest.group, () => []).add((i, dest));
    }

    final mainGroups = grouped.entries
        .where((e) => e.key != AppDestinationGroup.account)
        .toList(growable: false);
    final accountItems = grouped[AppDestinationGroup.account] ?? const [];

    return Container(
      width: 240,
      color: AppColors.slate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Row(
              children: [
                const AppBrandMark(size: 36, icon: Icons.storefront_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.businessName ?? 'DesarrolloModular',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.slateOnDark,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.slateOnDark, fontSize: 12),
                      ),
                      Text(
                        user.role.label,
                        style: const TextStyle(
                          color: AppColors.slateMutedOnDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF334155)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.md,
              ),
              children: [
                for (final entry in mainGroups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      entry.key.label.toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.slateMutedOnDark,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  for (final (index, destination) in entry.value)
                    _SidebarNavItem(
                      key: Key('shell_nav_${destination.id.name}'),
                      destination: destination,
                      selected: index == selectedIndex,
                      onTap: () => onSelected(index),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          ),
          if (accountItems.isNotEmpty) ...[
            const Divider(color: Color(0xFF334155)),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, destination) in accountItems)
                    _SidebarNavItem(
                      key: Key('shell_nav_${destination.id.name}'),
                      destination: destination,
                      selected: index == selectedIndex,
                      onTap: () => onSelected(index),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    super.key,
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.md),
          hoverColor: selected
              ? AppColors.primaryDark
              : Colors.white.withValues(alpha: 0.08),
          focusColor: Colors.white.withValues(alpha: 0.14),
          onFocusChange: (focused) => setState(() => _focused = focused),
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: _focused
                  ? Border.all(color: const Color(0xFF93C5FD), width: 2)
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? widget.destination.selectedIcon
                      : widget.destination.icon,
                  size: 20,
                  color: selected
                      ? Colors.white
                      : const Color(0xFFCBD5E1),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    widget.destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? Colors.white
                          : const Color(0xFFCBD5E1),
                      fontSize: 13,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InventoryModuleGate extends ConsumerWidget {
  const _InventoryModuleGate({required this.businessId, required this.child});

  final String businessId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabledAsync = ref.watch(isInventoryEnabledProvider(businessId));
    final theme = Theme.of(context);

    return enabledAsync.when(
      loading: () => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: AppSpacing.md),
            Text('Consultando módulos de la empresa...'),
          ],
        ),
      ),
      error: (error, _) {
        final message = error is ApiException
            ? error.userMessage
            : 'No se pudo consultar el estado del módulo Inventario.';
        return AppStateCard(
          icon: Icons.error_outline,
          iconColor: theme.colorScheme.error,
          title: 'Error al consultar módulos',
          message: message,
          action: FilledButton.icon(
            onPressed: () =>
                ref.invalidate(businessModulesProvider(businessId)),
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        );
      },
      data: (enabled) {
        if (!enabled) {
          return AppStateCard(
            cardKey: const Key('inventory_disabled_banner'),
            icon: Icons.lock_outline,
            iconColor: theme.colorScheme.secondary,
            title: 'Módulo Inventario deshabilitado',
            message:
                'El módulo de Inventario no está habilitado para tu empresa. '
                'Solicita a un PLATFORM_ADMIN que lo active. Tus datos se conservan.',
            action: OutlinedButton.icon(
              onPressed: () => ref.invalidate(
                businessModulesProvider(businessId),
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar estado'),
            ),
          );
        }

        return child;
      },
    );
  }
}

class _SalesModuleGate extends ConsumerWidget {
  const _SalesModuleGate({
    required this.businessId,
    required this.requireInventory,
    required this.child,
  });

  final String businessId;
  final bool requireInventory;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modulesAsync = ref.watch(businessModulesProvider(businessId));
    final theme = Theme.of(context);

    return modulesAsync.when(
      loading: () => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: AppSpacing.md),
            Text('Consultando módulos de la empresa...'),
          ],
        ),
      ),
      error: (error, _) {
        final message = error is ApiException
            ? error.userMessage
            : 'No se pudo consultar el estado del módulo Ventas.';
        return AppStateCard(
          icon: Icons.error_outline,
          iconColor: theme.colorScheme.error,
          title: 'Error al consultar módulos',
          message: message,
          action: FilledButton.icon(
            onPressed: () =>
                ref.invalidate(businessModulesProvider(businessId)),
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        );
      },
      data: (modules) {
        final salesEnabled = modules
            .any((m) => m.key == ModuleKey.sales && m.enabled);
        final inventoryEnabled = modules
            .any((m) => m.key == ModuleKey.inventory && m.enabled);

        if (!salesEnabled || (requireInventory && !inventoryEnabled)) {
          final title = !salesEnabled
              ? 'Módulo Ventas deshabilitado'
              : 'Módulo Inventario requerido';
          final message = !salesEnabled
              ? 'El módulo de Ventas no está habilitado para tu empresa. '
                  'Solicita a un PLATFORM_ADMIN que lo active.'
              : 'Para confirmar ventas se requiere que Inventario esté habilitado '
                  'junto con Ventas.';
          return AppStateCard(
            cardKey: const Key('sales_disabled_banner'),
            icon: Icons.lock_outline,
            iconColor: theme.colorScheme.secondary,
            title: title,
            message: message,
            action: OutlinedButton.icon(
              onPressed: () => ref.invalidate(
                businessModulesProvider(businessId),
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar estado'),
            ),
          );
        }

        return child;
      },
    );
  }
}

class _ProfileView extends ConsumerWidget {
  const _ProfileView({required this.user, required this.onSignOut});

  final User user;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const AppBrandMark(
                        size: 44,
                        icon: Icons.person_outline,
                        backgroundColor: AppColors.slate,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Perfil de cuenta',
                              style: theme.textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 2),
                            AppStatusBadge(
                              label: user.role.label,
                              tone: AppStatusTone.info,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const Divider(),
                  const SizedBox(height: AppSpacing.lg),
                  _InfoRow(label: 'Nombre', value: user.name),
                  _InfoRow(label: 'Correo', value: user.email),
                  _InfoRow(
                    label: 'Empresa',
                    value: user.businessName ?? (user.businessId == null ? 'Administración de plataforma' : 'Empresa asignada'),
                  ),
                  if (user.role == UserRole.employee && user.employeeAccess.isEmpty)
                    const Text('Tu cuenta aún no tiene accesos a Inventario ni Ventas. Consulta con tu administrador.'),
                  const SizedBox(height: AppSpacing.lg),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final auth = ref.read(authRepositoryProvider);
                      final changed = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => PasswordDialog(
                          title: 'Cambiar mi contraseña',
                          requiresCurrentPassword: true,
                          onSave: auth.changePassword,
                        ),
                      );
                      if (changed != true || !context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Contraseña actualizada. Inicia sesión de nuevo.')),
                      );
                      await ref.read(authControllerProvider.notifier).logout();
                    },
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Cambiar mi contraseña'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  FilledButton.tonalIcon(
                    key: const Key('profile_logout_button'),
                    onPressed: onSignOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Cerrar sesión'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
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
          SelectableText(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
