import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/models/login_portal.dart';
import 'package:vehicle_maintenance/models/portal_hint.dart';
import 'package:vehicle_maintenance/widgets/wrong_portal_notice.dart';

/// O aviso aparece logo depois de a pessoa tocar em "Entrar", então o teclado
/// ainda está aberto; e o app não trava orientação. Nas duas situações a altura
/// que sobra para o diálogo é bem menor que a da superfície padrão de teste.
Future<Future<LoginPortal?>> showNotice(
  WidgetTester tester, {
  required Size logicalSize,
  required List<PortalHint> hints,
  double keyboardHeight = 0,
}) async {
  const ratio = 2.0;
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = logicalSize * ratio;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboardHeight * ratio);
  addTearDown(tester.view.reset);

  late BuildContext pageContext;

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          pageContext = context;
          return const Scaffold(body: SizedBox.expand());
        },
      ),
    ),
  );

  final chosen = showWrongPortalNotice(
    pageContext,
    attempted: LoginPortal.oficina,
    hints: hints,
  );

  await tester.pumpAndSettle();

  return chosen;
}

const threeAreas = [
  PortalHint(portal: 'usuario', label: 'Proprietário'),
  PortalHint(portal: 'lojista', label: 'Lojista'),
  PortalHint(portal: 'admin', label: 'Administrador'),
];

void main() {
  testWidgets('em paisagem as três áreas caibam, e a última ainda recebe toque',
      (tester) async {
    // Sem rolagem o conteúdo estourava 120 px aqui, e em release a última área
    // saía cortada: o atalho ficava invisível e sem toque.
    final chosen = await showNotice(
      tester,
      logicalSize: const Size(740, 360),
      hints: threeAreas,
    );

    expect(tester.takeException(), isNull);

    final lastOption = find.byKey(const Key('wrong_portal_option_admin'));
    await tester.scrollUntilVisible(lastOption, 80);
    expect(lastOption, findsOneWidget);

    final dealer = find.byKey(const Key('wrong_portal_option_lojista'));
    await tester.ensureVisible(dealer);
    await tester.pumpAndSettle();
    await tester.tap(dealer);
    await tester.pumpAndSettle();

    expect(await chosen, LoginPortal.lojista);
  });

  testWidgets('em retrato com o teclado aberto o conteúdo não estoura',
      (tester) async {
    await showNotice(
      tester,
      logicalSize: const Size(390, 844),
      keyboardHeight: 336,
      hints: threeAreas,
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('wrong_portal_notice')), findsOneWidget);
  });

  testWidgets('duas áreas em retrato com o teclado aberto também não estouram',
      (tester) async {
    await showNotice(
      tester,
      logicalSize: const Size(390, 844),
      keyboardHeight: 336,
      hints: threeAreas.take(2).toList(),
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('wrong_portal_notice')), findsOneWidget);
  });
}
