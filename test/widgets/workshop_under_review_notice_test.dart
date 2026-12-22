import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/widgets/workshop_under_review_notice.dart';

void main() {
  Widget host({bool rejected = false}) => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showWorkshopUnderReviewNotice(context, rejected: rejected),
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

  testWidgets('a rejected workshop is told so, not asked to wait',
      (tester) async {
    await tester.pumpWidget(host(rejected: true));

    await tester.tap(find.text('registrar'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('workshop_rejected_notice')), findsOneWidget);
    expect(find.byKey(const Key('workshop_under_review_notice')), findsNothing);
    expect(find.text('Cadastro recusado'), findsOneWidget);
    expect(find.textContaining(workshopRejectedMessage), findsOneWidget);
    expect(find.textContaining('análise'), findsNothing);
    expect(find.textContaining('quando a equipe aprovar'), findsNothing);

    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();

    expect(find.text('Cadastro recusado'), findsNothing);
  });
}
