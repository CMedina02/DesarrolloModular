import 'package:flutter/material.dart';
import 'package:inventario_comercial/core/models/enums.dart';

enum AppDestinationId {
  businesses,
  users,
  modules,
  products,
  newSale,
  salesHistory,
  categories,
  movements,
  history,
  employees,
  profile,
}

enum AppDestinationGroup {
  platform('Plataforma'),
  sales('Ventas'),
  inventory('Inventario'),
  business('Empresa'),
  account('Cuenta');

  const AppDestinationGroup(this.label);
  final String label;
}

@immutable
class AppDestination {
  const AppDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.group,
    required this.description,
  });

  final AppDestinationId id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final AppDestinationGroup group;
  final String description;
}

/// Returns the permitted navigation destinations for [role].
List<AppDestination> destinationsForRole(UserRole role) {
  switch (role) {
    case UserRole.platformAdmin:
      return const [
        AppDestination(
          id: AppDestinationId.businesses,
          label: 'Empresas',
          icon: Icons.storefront_outlined,
          selectedIcon: Icons.storefront,
          group: AppDestinationGroup.platform,
          description:
              'Alta, consulta y activación de empresas en la instalación (F04).',
        ),
        AppDestination(
          id: AppDestinationId.users,
          label: 'Usuarios',
          icon: Icons.people_outline,
          selectedIcon: Icons.people,
          group: AppDestinationGroup.platform,
          description:
              'Administración de cuentas ADMIN y EMPLOYEE por empresa (F04).',
        ),
        AppDestination(
          id: AppDestinationId.modules,
          label: 'Módulos',
          icon: Icons.extension_outlined,
          selectedIcon: Icons.extension,
          group: AppDestinationGroup.platform,
          description:
              'Habilitación y deshabilitación de módulos por empresa (F04).',
        ),
        AppDestination(
          id: AppDestinationId.profile,
          label: 'Perfil',
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          group: AppDestinationGroup.account,
          description: 'Información de la cuenta y cierre de sesión.',
        ),
      ];
    case UserRole.admin:
      return const [
        AppDestination(
          id: AppDestinationId.products,
          label: 'Catálogo',
          icon: Icons.inventory_2_outlined,
          selectedIcon: Icons.inventory_2,
          group: AppDestinationGroup.inventory,
          description:
              'Consulta, alta, edición y desactivación de productos de tu empresa (F06).',
        ),
        AppDestination(
          id: AppDestinationId.newSale,
          label: 'Nueva venta',
          icon: Icons.point_of_sale_outlined,
          selectedIcon: Icons.point_of_sale,
          group: AppDestinationGroup.sales,
          description:
              'Caja rápida con descuento automático de existencias (F13).',
        ),
        AppDestination(
          id: AppDestinationId.salesHistory,
          label: 'Ventas',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long,
          group: AppDestinationGroup.sales,
          description:
              'Historial paginado y detalle por folio de ventas confirmadas (F14).',
        ),
        AppDestination(
          id: AppDestinationId.categories,
          label: 'Categorías',
          icon: Icons.category_outlined,
          selectedIcon: Icons.category,
          group: AppDestinationGroup.inventory,
          description: 'Gestión de categorías de inventario de tu empresa (F05).',
        ),
        AppDestination(
          id: AppDestinationId.movements,
          label: 'Movimientos',
          icon: Icons.swap_horiz_outlined,
          selectedIcon: Icons.swap_horiz,
          group: AppDestinationGroup.inventory,
          description:
              'Registro de entradas, salidas y ajustes de existencias (F07).',
        ),
        AppDestination(
          id: AppDestinationId.history,
          label: 'Historial',
          icon: Icons.history_outlined,
          selectedIcon: Icons.history,
          group: AppDestinationGroup.inventory,
          description:
              'Consulta paginada y filtrada del historial de movimientos (F08).',
        ),
        AppDestination(
          id: AppDestinationId.employees,
          label: 'Empleados',
          icon: Icons.badge_outlined,
          selectedIcon: Icons.badge,
          group: AppDestinationGroup.business,
          description:
              'Administración de cuentas EMPLOYEE de tu empresa (F04).',
        ),
        AppDestination(
          id: AppDestinationId.profile,
          label: 'Perfil',
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          group: AppDestinationGroup.account,
          description: 'Información de la cuenta y cierre de sesión.',
        ),
      ];
    case UserRole.employee:
      return const [
        AppDestination(
          id: AppDestinationId.products,
          label: 'Catálogo',
          icon: Icons.inventory_2_outlined,
          selectedIcon: Icons.inventory_2,
          group: AppDestinationGroup.inventory,
          description:
              'Consulta de productos activos de tu empresa (F06).',
        ),
        AppDestination(
          id: AppDestinationId.newSale,
          label: 'Nueva venta',
          icon: Icons.point_of_sale_outlined,
          selectedIcon: Icons.point_of_sale,
          group: AppDestinationGroup.sales,
          description:
              'Caja rápida con descuento automático de existencias (F13).',
        ),
        AppDestination(
          id: AppDestinationId.salesHistory,
          label: 'Ventas',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long,
          group: AppDestinationGroup.sales,
          description:
              'Historial paginado y detalle por folio de ventas confirmadas (F14).',
        ),
        AppDestination(
          id: AppDestinationId.categories,
          label: 'Categorías',
          icon: Icons.category_outlined,
          selectedIcon: Icons.category,
          group: AppDestinationGroup.inventory,
          description: 'Consulta de categorías de tu empresa (F05).',
        ),
        AppDestination(
          id: AppDestinationId.movements,
          label: 'Movimientos',
          icon: Icons.swap_horiz_outlined,
          selectedIcon: Icons.swap_horiz,
          group: AppDestinationGroup.inventory,
          description: 'Registro de entradas y salidas de inventario (F07).',
        ),
        AppDestination(
          id: AppDestinationId.profile,
          label: 'Perfil',
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          group: AppDestinationGroup.account,
          description: 'Información de la cuenta y cierre de sesión.',
        ),
      ];
  }
}

/// Returns the section title matching the authenticated user's role.
String sectionTitleForRole(UserRole role) {
  switch (role) {
    case UserRole.platformAdmin:
      return 'Administración de instalación';
    case UserRole.admin:
      return 'Administración de empresa';
    case UserRole.employee:
      return 'Operación de inventario';
  }
}
