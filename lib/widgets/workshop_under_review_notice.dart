import 'package:flutter/material.dart';

import '../services/api_error.dart';

/// Explica à oficina em análise por que a escrita não passou.
///
/// Vem em diálogo, e não em `SnackBar`, porque hoje a pessoa só descobre a
/// espera depois de preencher a OS inteira: um aviso que se apaga em segundos
/// deixa a tela parecendo quebrada. O 403 do `EnsureWorkshopApproved` chega como
/// [ApiException.isWorkshopUnderReview].
Future<void> showWorkshopUnderReviewNotice(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('workshop_under_review_notice'),
      icon: const Icon(Icons.hourglass_top_outlined),
      title: const Text('Cadastro em análise'),
      content: const Text(
        '$workshopUnderReviewMessage\n\n'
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
