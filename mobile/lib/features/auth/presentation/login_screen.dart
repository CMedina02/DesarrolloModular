import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/app/router.dart';
import 'package:inventario_comercial/app/theme.dart';
import 'package:inventario_comercial/core/config/app_config.dart';
import 'package:inventario_comercial/core/config/app_config_provider.dart';
import 'package:inventario_comercial/core/widgets/app_components.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';
import 'package:inventario_comercial/features/auth/application/auth_state.dart';

/// Sign-in screen for `POST /auth/login`.
///
/// Implements the 60-20-10 Material 3 layout: split brand + form panel on
/// desktop (`>= 840px`) and a compact focused card on mobile (`~390px`).
/// Preserves form inputs on error and disables submit while a request is in
/// flight to prevent duplicate submissions.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final authState = ref.read(authControllerProvider);
    if (authState.status == AuthStatus.authenticating) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    await ref.read(authControllerProvider.notifier).login(
          email: _emailController.text,
          password: _passwordController.text,
        );
  }

  void _openEnvironment() {
    Navigator.of(context).pushNamed(AppRoutes.environment);
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final config = ref.watch(appConfigProvider);
    final isSubmitting = authState.status == AuthStatus.authenticating;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBrandMark(size: 30, icon: Icons.storefront_outlined),
            SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                'Inventario Comercial 1.0',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Configuración de entorno',
            icon: const Icon(Icons.tune),
            onPressed: _openEnvironment,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 840;
          final formCard = _buildFormCard(
            context: context,
            authState: authState,
            config: config,
            isSubmitting: isSubmitting,
            compact: !isDesktop,
          );

          if (!isDesktop) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: formCard,
                ),
              ),
            );
          }

          return Row(
            children: [
              // 20% Secondary structural brand panel
              Expanded(
                flex: 5,
                child: _BrandPanel(environment: config.environment),
              ),
              // 60% Neutral canvas + white surface card
              Expanded(
                flex: 7,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.xxxl),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: formCard,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFormCard({
    required BuildContext context,
    required AuthState authState,
    required AppConfig config,
    required bool isSubmitting,
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final padding = compact ? AppSpacing.xl : AppSpacing.xxxl;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (compact) ...[
                  const Center(
                    child: AppBrandMark(
                      size: 48,
                      icon: Icons.storefront_outlined,
                      backgroundColor: AppColors.slate,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(
                  'Iniciar sesión',
                  style: theme.textTheme.headlineSmall,
                  textAlign: compact ? TextAlign.center : TextAlign.start,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'DesarrolloModular · ${config.environment}',
                  style: theme.textTheme.bodySmall,
                  textAlign: compact ? TextAlign.center : TextAlign.start,
                ),
                const SizedBox(height: AppSpacing.xl),
                if (authState.errorMessage != null) ...[
                  AppErrorBanner(
                    key: const Key('login_error_banner'),
                    message: authState.errorMessage!,
                    retryAfterSeconds: authState.retryAfterSeconds,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                TextFormField(
                  key: const Key('login_email_field'),
                  controller: _emailController,
                  enabled: !isSubmitting,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                  validator: (value) {
                    final trimmed = value?.trim() ?? '';
                    if (trimmed.isEmpty) {
                      return 'Ingresa tu correo electrónico.';
                    }
                    if (!trimmed.contains('@')) {
                      return 'Ingresa un correo electrónico válido.';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('login_password_field'),
                  controller: _passwordController,
                  focusNode: _passwordFocusNode,
                  enabled: !isSubmitting,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Contraseña',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? 'Mostrar contraseña'
                          : 'Ocultar contraseña',
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Ingresa tu contraseña.';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton(
                  key: const Key('login_submit_button'),
                  onPressed: isSubmitting ? null : _submit,
                  child: isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Entrar'),
                ),
                const SizedBox(height: AppSpacing.lg),
                const Divider(),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'API: ${config.apiBaseUrl}',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.environment});

  final String environment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: AppColors.slate,
      padding: const EdgeInsets.all(AppSpacing.xxxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Row(
            children: [
              AppBrandMark(size: 42, icon: Icons.storefront_outlined),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DesarrolloModular',
                      style: TextStyle(
                        color: AppColors.slateOnDark,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Plataforma Comercial',
                      style: TextStyle(
                        color: AppColors.slateMutedOnDark,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Inventario y punto de venta en un solo lugar.',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: AppColors.slateOnDark,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              const Text(
                'Controla existencias con precisión decimal, administra roles '
                'por empresa y prepara tus operaciones diarias de mostrador.',
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              const Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  _DarkFeaturePill(
                    icon: Icons.inventory_2_outlined,
                    label: 'Inventario',
                  ),
                  _DarkFeaturePill(
                    icon: Icons.point_of_sale_outlined,
                    label: 'Ventas POS',
                  ),
                  _DarkFeaturePill(
                    icon: Icons.verified_user_outlined,
                    label: 'Roles y control',
                  ),
                ],
              ),
            ],
          ),
          Text(
            'Sesión protegida con JWT · Entorno $environment',
            style: const TextStyle(
              color: AppColors.slateMutedOnDark,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkFeaturePill extends StatelessWidget {
  const _DarkFeaturePill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.slateOnDark),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.slateOnDark,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
