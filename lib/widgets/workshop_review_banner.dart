import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/workshop_review_status.dart';
import '../services/auth_service.dart';

/// Aviso na Home para a oficina que ainda não escreve: diz o estado do cadastro
/// e por que as ações de registro não estão lá.
///
/// Sem ele, esconder os botões deixaria o app parecendo sem recurso — a pessoa
/// veria uma Home vazia e nenhuma explicação. Some sozinho quando a oficina é
/// aprovada, quando a conta não é de oficina e quando o app não sabe o estado
/// (usuário gravado antes de a API mandar `workshop_status`), caso em que o 403
/// do `EnsureWorkshopApproved` segue como última linha.
class WorkshopReviewBanner extends StatelessWidget {
  const WorkshopReviewBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();

    if (!auth.workshopWritesBlocked) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final review = auth.workshopReview;
    final rejected = review == WorkshopReviewStatus.rejected;

    final background = rejected
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.secondaryContainer;
    final foreground = rejected
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSecondaryContainer;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        key: const Key('workshop_review_banner'),
        margin: EdgeInsets.zero,
        color: background,
        child: ListTile(
          leading: Icon(
            rejected ? Icons.report_outlined : Icons.hourglass_top_outlined,
            color: foreground,
          ),
          title: Text(
            review.noticeTitle,
            style: TextStyle(fontWeight: FontWeight.bold, color: foreground),
          ),
          subtitle: Text(
            review.noticeMessage,
            style: TextStyle(color: foreground),
          ),
        ),
      ),
    );
  }
}
