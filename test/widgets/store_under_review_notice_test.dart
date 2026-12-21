import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/widgets/store_under_review_notice.dart';

void main() {
  Widget host() => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStoreUnderReviewNotice(context),
              child: const Text('salvar'),
            ),
          ),
        ),
      );

  testWidgets('explains the wait in Portuguese, without the API English',
      (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('salvar'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('store_under_review_notice')),
      findsOneWidget,
    );
    expect(find.text('Loja em análise'), findsOneWidget);
    expect(
      find.textContaining('Sua loja ainda está em análise'),
      findsOneWidget,
    );
    expect(find.textContaining('under review'), findsNothing);
  });

  testWidgets('stays on screen until the store dismisses it', (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('salvar'));
    await tester.pumpAndSettle();

    // Ao contrário do SnackBar, o aviso não se apaga sozinho: o lojista
    // preencheu o veículo inteiro antes de descobrir a espera.
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Loja em análise'), findsOneWidget);

    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();

    expect(find.text('Loja em análise'), findsNothing);
  });

  testWidgets('carries the same wording the API error maps to', (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('salvar'));
    await tester.pumpAndSettle();

    expect(find.textContaining(storeUnderReviewMessage), findsOneWidget);
  });
}
