import 'package:flutter/material.dart';

import '../models/login_portal.dart';
import '../models/portal_hint.dart';

/// As áreas que vale oferecer a quem errou o portal: tira a que ela acabou de
/// tentar, que o backend não manda mas também não custa descartar aqui.
List<PortalHint> portalsOtherThan(
  LoginPortal attempted,
  List<PortalHint> hints,
) =>
    hints
        .where((hint) => hint.loginPortal != attempted)
        .toList(growable: false);

/// Diz em que área aquele e-mail entra e leva até ela.
///
/// Antes o 403 `WRONG_PORTAL` virava "Esta conta não tem acesso a este portal.",
/// indistinguível de senha errada: a pessoa ficava tentando a mesma senha na
/// mesma tela. Devolve a área escolhida, ou `null` se ela só fechou o aviso.
Future<LoginPortal?> showWrongPortalNotice(
  BuildContext context, {
  required LoginPortal attempted,
  required List<PortalHint> hints,
}) {
  return showDialog<LoginPortal>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('wrong_portal_notice'),
      // Rola de propósito: com duas áreas na lista o conteúdo já não cabe em
      // paisagem nem em retrato com o teclado aberto, e sem isto o `Column`
      // estoura — em release a última área sai cortada, sem toque, que é
      // justamente o atalho que este aviso existe para dar.
      scrollable: true,
      title: const Text('Esta conta entra em outra área'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hints.length == 1
                ? 'Este e-mail não entra na ${attempted.title}, '
                    'e sim na ${hints.single.title}.'
                : 'Este e-mail não entra na ${attempted.title}. '
                    'Ele abre estas áreas:',
          ),
          const SizedBox(height: 8),
          ...hints.map(
            (hint) => _PortalOption(
              hint: hint,
              onPick: (portal) => Navigator.of(dialogContext).pop(portal),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
}

class _PortalOption extends StatelessWidget {
  const _PortalOption({required this.hint, required this.onPick});

  final PortalHint hint;
  final ValueChanged<LoginPortal> onPick;

  @override
  Widget build(BuildContext context) {
    final portal = hint.loginPortal;

    // Área que o app não abre — hoje o Painel administrador, que é só web. Fica
    // listada, sem toque: esconder faria a conta parecer inexistente.
    if (portal == null || !hint.isReachableInApp) {
      return ListTile(
        key: Key('wrong_portal_option_${hint.portal}'),
        contentPadding: EdgeInsets.zero,
        enabled: false,
        leading: Icon(portal?.icon ?? Icons.lock_outline),
        title: Text(hint.title),
        subtitle: const Text('Disponível só no site'),
      );
    }

    return ListTile(
      key: Key('wrong_portal_option_${hint.portal}'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(portal.icon, color: portal.accent),
      title: Text(hint.title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => onPick(portal),
    );
  }
}
