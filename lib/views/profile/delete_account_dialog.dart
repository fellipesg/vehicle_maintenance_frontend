import 'package:flutter/material.dart';

import '../../services/api_error.dart';
import '../../services/auth_service.dart';

/// Como a pessoa saiu do [DeleteAccountDialog]. Cancelar devolve `null`.
enum DeleteAccountOutcome {
  /// A API confirmou a exclusão e a sessão local já foi limpa.
  deleted,

  /// Quer o link de confirmação por e-mail, pelo site.
  emailLink,
}

/// Confirma a exclusão da conta.
///
/// A API exige a senha atual. Quem entrou só pelo Google ou pela Apple não tem
/// senha para informar, então vê apenas o caminho do link por e-mail. O link
/// aparece também para os demais porque conta social antiga vem com
/// `has_password: true` sem que a pessoa conheça a senha.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.authService});

  final AuthService authService;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _passwordController = TextEditingController();
  late final bool _hasPassword = widget.authService.hasPassword;

  bool _isDeleting = false;
  bool _obscure = true;
  String? _passwordError;
  String? _generalError;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final password = _passwordController.text;

    if (password.isEmpty) {
      setState(() => _passwordError = 'Informe sua senha');
      return;
    }

    setState(() {
      _isDeleting = true;
      _passwordError = null;
      _generalError = null;
    });

    try {
      await widget.authService.deleteAccount(currentPassword: password);

      if (mounted) {
        Navigator.of(context).pop(DeleteAccountOutcome.deleted);
      }
    } catch (e) {
      if (!mounted) {
        return;
      }

      final error = ApiException.from(e);
      final passwordError = error.errorFor('current_password');
      setState(() {
        _isDeleting = false;
        _passwordError = passwordError;
        _generalError = passwordError == null ? error.message : null;
      });
    }
  }

  void _useEmailLink() =>
      Navigator.of(context).pop(DeleteAccountOutcome.emailLink);

  @override
  Widget build(BuildContext context) {
    final generalError = _generalError;

    return PopScope(
      // Fechar no meio do pedido esconderia o resultado de algo irreversível.
      canPop: !_isDeleting,
      child: AlertDialog(
        title: const Text('Excluir conta'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Isso remove seus dados pessoais e encerra o acesso. '
              'O histórico de manutenções permanece no chassi do veículo. '
              'Esta ação não pode ser desfeita.',
            ),
            const SizedBox(height: 16),
            if (_hasPassword) ...[
              TextField(
                key: const Key('delete_account_password_field'),
                controller: _passwordController,
                obscureText: _obscure,
                enabled: !_isDeleting,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: 'Senha atual',
                  border: const OutlineInputBorder(),
                  errorText: _passwordError,
                  // A mensagem de conta social explica o caminho sem senha.
                  errorMaxLines: 6,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscure ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                    tooltip: _obscure ? 'Mostrar senha' : 'Ocultar senha',
                  ),
                ),
              ),
              if (generalError != null) ...[
                const SizedBox(height: 8),
                Text(
                  generalError,
                  key: const Key('delete_account_error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                key: const Key('delete_account_email_link'),
                onPressed: _isDeleting ? null : _useEmailLink,
                child: const Text(
                  'Não sabe sua senha? Excluir por link no e-mail',
                  textAlign: TextAlign.center,
                ),
              ),
            ] else
              const Text(
                'Sua conta não tem senha. Para confirmar que é você, peça no '
                'nosso site o link de exclusão, que chega por e-mail.',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isDeleting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          if (_hasPassword)
            TextButton(
              key: const Key('delete_account_submit'),
              onPressed: _isDeleting ? null : _delete,
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: _isDeleting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Excluir conta'),
            )
          else
            TextButton(
              key: const Key('delete_account_email_link'),
              onPressed: _useEmailLink,
              child: const Text('Abrir o site'),
            ),
        ],
      ),
    );
  }
}
