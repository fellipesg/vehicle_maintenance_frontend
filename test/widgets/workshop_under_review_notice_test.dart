import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/widgets/workshop_under_review_notice.dart';

void main() {
  Widget host() => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWorkshopUnderReviewNotice(context),
              child: const Text('registrar'),
            ),
          ),
        ),
      );

  testWidgets('explains the wait in Portuguese, without the API English',
      (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('registrar'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('workshop_under_review_notice')),
      findsOneWidget,
    );
    expect(find.text('Cadastro em análise'), findsOneWidget);
    expect(
      find.textContaining('Sua oficina ainda está em análise'),
      findsOneWidget,
    );
    expect(find.textContaining('under review'), findsNothing);
  });

  testWidgets('stays on screen until the workshop dismisses it',
      (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('registrar'));
    await tester.pumpAndSettle();

    // Ao contrário do SnackBar, o aviso não se apaga sozinho: a oficina
    // preencheu a OS inteira antes de descobrir a espera.
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Cadastro em análise'), findsOneWidget);

    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();

    expect(find.text('Cadastro em análise'), findsNothing);
  });

  testWidgets('carries the same wording the API error maps to', (tester) async {
    await tester.pumpWidget(host());

    await tester.tap(find.text('registrar'));
    await tester.pumpAndSettle();

    expect(find.textContaining(workshopUnderReviewMessage), findsOneWidget);
  });
}
