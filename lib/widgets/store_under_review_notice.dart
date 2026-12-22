import 'package:flutter/material.dart';

import '../services/api_error.dart';

/// Explica ao lojista com a loja em análise por que a escrita não passou.
///
/// Diálogo, e não `SnackBar`, pelo mesmo motivo do aviso da oficina: o lojista
/// só descobre a espera depois de preencher o veículo ou a manutenção inteira,
/// e um aviso que se apaga em segundos deixa a tela parecendo quebrada. O 403
/// do `EnsureGarageApproved` chega como [ApiException.isStoreUnderReview].
Future<void> showStoreUnderReviewNotice(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('store_under_review_notice'),
      icon: const Icon(Icons.hourglass_top_outlined),
      title: const Text('Loja em análise'),
      content: const Text(
        '$storeUnderReviewMessage\n\n'
        'Até lá você continua consultando seus veículos e manutenções. '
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
