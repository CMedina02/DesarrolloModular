import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inventario_comercial/core/network/api_exception.dart';
import 'package:inventario_comercial/features/auth/application/auth_controller.dart';

class PasswordDialog extends ConsumerStatefulWidget {
  const PasswordDialog({
    super.key,
    required this.title,
    required this.onSave,
    this.requiresCurrentPassword = false,
  });

  final String title;
  final Future<void> Function(String currentPassword, String newPassword)
  onSave;
  final bool requiresCurrentPassword;

  @override
  ConsumerState<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirmation = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_current.text, _next.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isAuthFailure) {
        Navigator.of(context).pop(false);
        await ref
            .read(authControllerProvider.notifier)
            .handleSessionExpired(message: error.userMessage);
        return;
      }
      setState(() {
        _saving = false;
        _error = error.userMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'No se pudo guardar la contraseña.';
      });
    }
  }

  Widget _field(
    String label,
    TextEditingController controller,
    String? Function(String?) validate,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        enabled: !_saving,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        validator: validate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Form(
          key: _form,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.requiresCurrentPassword)
                  _field(
                    'Contraseña actual',
                    _current,
                    (value) => (value ?? '').isEmpty
                        ? 'Escribe tu contraseña actual.'
                        : null,
                  ),
                _field('Nueva contraseña', _next, (value) {
                  final length = (value ?? '').runes.length;
                  if (length < 8 || length > 256) {
                    return 'Usa entre 8 y 256 caracteres.';
                  }
                  if (widget.requiresCurrentPassword &&
                      value == _current.text) {
                    return 'Elige una contraseña distinta.';
                  }
                  return null;
                }),
                _field(
                  'Confirma la nueva contraseña',
                  _confirmation,
                  (value) => value != _next.text
                      ? 'Las contraseñas deben coincidir.'
                      : null,
                ),
                if (_error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Guardando…' : 'Guardar contraseña'),
          ),
        ],
      ),
    );
  }
}
