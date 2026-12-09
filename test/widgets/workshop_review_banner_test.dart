import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/widgets/workshop_review_banner.dart';

class _FakeTokenStorage implements AuthTokenStorage {
  @override
  Future<void> deleteToken() async {}

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeToken(String value) async {}
}

class _FakeFcmService extends Fake implements FcmService {
  @override
  Future<void> removeToken() async {}

  @override
  Future<void> registerTokenAfterAuth() async {}
}

/// Conta real, gravada como o login grava, para o banner decidir pelos mesmos
/// getters de produção.
Future<AuthService> accountWith(Map<String, dynamic> user) async {
  final auth = AuthService(
    ApiService(baseUrl: 'http://test'),
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );

  await auth.saveUser(user);

  return auth;
}

Future<void> pumpBanner(WidgetTester tester, AuthService auth) async {
  await tester.pumpWidget(
    Provider<AuthService>.value(
      value: auth,
      child: const MaterialApp(
        home: Scaffold(body: WorkshopReviewBanner()),
      ),
    ),
  );

  await tester.pumpAndSettle();
}

Map<String, dynamic> workshop({Object? status = 'pending'}) => {
      'id': 7,
      'name': 'Oficina Teste',
      'user_type': 'workshop',
      'workshop_id': 3,
      'workshop_status': status,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('em análise: diz o estado e o que volta a funcionar',
      (tester) async {
    await pumpBanner(tester, await accountWith(workshop()));

    expect(find.byKey(const Key('workshop_review_banner')), findsOneWidget);
    expect(find.text('Oficina em análise'), findsOneWidget);
    expect(
      find.textContaining('assim que a análise terminar'),
      findsOneWidget,
    );
  });

  testWidgets('recusada: não promete espera que não existe', (tester) async {
    await pumpBanner(
      tester,
      await accountWith(workshop(status: 'rejected')),
    );

    expect(find.text('Cadastro recusado'), findsOneWidget);
    expect(find.textContaining('análise'), findsNothing);
    expect(find.textContaining('Fale com a equipe'), findsOneWidget);
  });

  testWidgets('aprovada não vê banner nenhum', (tester) async {
    await pumpBanner(
      tester,
      await accountWith(workshop(status: 'approved')),
    );

    expect(find.byKey(const Key('workshop_review_banner')), findsNothing);
  });

  testWidgets('oficina ainda não cadastrada não é tratada como espera',
      (tester) async {
    await pumpBanner(tester, await accountWith(workshop(status: null)));

    expect(find.byKey(const Key('workshop_review_banner')), findsNothing);
  });

  testWidgets('conta gravada antes do campo não vê banner', (tester) async {
    // Sem a chave o app não sabe, e esconder coisa de uma oficina que escreve
    // normalmente seria pior que esperar o 403.
    final auth = await accountWith(const {
      'id': 7,
      'user_type': 'workshop',
      'workshop_id': 3,
    });

    await pumpBanner(tester, auth);

    expect(find.byKey(const Key('workshop_review_banner')), findsNothing);
  });

  testWidgets('proprietário nunca vê banner de oficina', (tester) async {
    // Nenhuma conta de proprietário deveria trazer o campo, mas se trouxer o
    // banner continua sendo assunto de oficina.
    final auth = await accountWith(const {
      'id': 1,
      'user_type': 'user',
      'workshop_status': 'pending',
    });

    await pumpBanner(tester, auth);

    expect(find.byKey(const Key('workshop_review_banner')), findsNothing);
  });
}
