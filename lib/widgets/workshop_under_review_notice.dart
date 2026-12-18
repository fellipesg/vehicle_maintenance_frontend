import 'package:flutter/material.dart';

import '../services/api_error.dart';

/// Explica à oficina barrada pelo portão por que a escrita não passou.
///
/// Vem em diálogo, e não em `SnackBar`, porque hoje a pessoa só descobre a
/// espera depois de preencher a OS inteira: um aviso que se apaga em segundos
/// deixa a tela parecendo quebrada. O 403 do `EnsureWorkshopApproved` chega como
/// [ApiException.isWorkshopUnderReview] ou, com [rejected], como
/// [ApiException.isWorkshopRejected] — e aí o texto não fala em espera, porque
/// não há o que esperar.
Future<void> showWorkshopUnderReviewNotice(
  BuildContext context, {
  bool rejected = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: Key(rejected
          ? 'workshop_rejected_notice'
          : 'workshop_under_review_notice'),
      icon:
          Icon(rejected ? Icons.block_outlined : Icons.hourglass_top_outlined),
      title: Text(rejected ? 'Cadastro recusado' : 'Cadastro em análise'),
      content: Text(
        rejected
            ? '$workshopRejectedMessage\n\n'
                'Você continua consultando veículos e OS já registradas.'
            : '$workshopUnderReviewMessage\n\n'
                'Até lá você continua consultando veículos e OS já registradas. '
                'Nada do que você preencheu foi perdido.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Entendi'),
        ),
      ],
    ),
  );
}
