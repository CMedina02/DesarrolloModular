import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/config/app_config.dart';
import 'package:inventario_comercial/core/config/app_config_provider.dart';

/// Displays the active public client configuration.
class EnvironmentScreen extends ConsumerWidget {
  const EnvironmentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuración de entorno'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            children: [
              _ConfigTile(
                label: 'Entorno (APP_ENV)',
                value: config.environment,
              ),
              const SizedBox(height: AppSpacing.md),
              _ConfigTile(
                label: 'URL base (API_BASE_URL)',
                value: config.apiBaseUrl,
                isMono: true,
              ),
              const SizedBox(height: AppSpacing.md),
              const _ConfigTile(
                label: 'Prefijo de API',
                value: AppConfig.apiPrefix,
                isMono: true,
              ),
              const SizedBox(height: AppSpacing.md),
              _ConfigTile(
                label: 'Base completa de endpoints',
                value: config.apiBaseWithPrefix,
                isMono: true,
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                'La URL base se configura al ejecutar la app con '
                '--dart-define=API_BASE_URL=<url> sin modificar el código fuente.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfigTile extends StatelessWidget {
  const _ConfigTile({
    required this.label,
    required this.value,
    this.isMono = false,
  });

  final String label;
  final String value;
  final bool isMono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              value,
              style: isMono
                  ? AppTextStyles.mono(theme.textTheme.bodyLarge)
                  : theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}
