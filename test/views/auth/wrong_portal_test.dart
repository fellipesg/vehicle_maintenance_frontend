import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vehicle_maintenance/models/login_portal.dart';
import 'package:vehicle_maintenance/models/login_result.dart';
import 'package:vehicle_maintenance/models/portal_hint.dart';
import 'package:vehicle_maintenance/repositories/vehicle_repository.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/services/notification_inbox.dart';
import 'package:vehicle_maintenance/services/workshop_records_inbox.dart';
import 'package:vehicle_maintenance/views/auth/login_page.dart';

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

/// Recusa o login como a API recusa área errada, com o erro que `AuthService`
/// já levanta a partir do corpo do 403.
class _RefusingAuthService extends AuthService {
  _RefusingAuthService(this.error)
      : super(
          ApiService(baseUrl: 'http://test'),
          tokenStorage: _FakeTokenStorage(),
          fcmService: _FakeFcmService(),
        );

  final ApiException error;

  @override
  Future<LoginResult> login(
    String email,
    String password, {
    String? portal,
  }) async =>
      throw error;
}

ApiException wrongPortal(List<PortalHint> portals) => ApiException(
      'This account does not have access to this portal.',
      statusCode: 403,
      errorCode: 'WRONG_PORTAL',
      portals: portals,
    );

ApiService mockApiService() {
  final apiService = ApiService(baseUrl: 'http://test');
  apiService.dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (options.path == '/my-vehicles') {
          handler.resolve(
            Response(
              requestOptions: options,
              data: const {'success': true, 'data': []},
            ),
          );
          return;
        }

        handler.next(options);
      },
    ),
  );

  return apiService;
}

Future<void> pumpLogin(
  WidgetTester tester, {
  required LoginPortal portal,
  required AuthService authService,
}) async {
  final api = mockApiService();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<AuthService>.value(value: authService),
        Provider<ApiService>.value(value: api),
        ChangeNotifierProvider<VehicleRepository>(
          create: (_) => VehicleRepository(api),
        ),
        ChangeNotifierProvider<NotificationInbox>(
          create: (_) => NotificationInbox(api),
        ),
        ChangeNotifierProvider<WorkshopRecordsInbox>(
          create: (_) => WorkshopRecordsInbox(api),
        ),
      ],
      child: MaterialApp(
        home: LoginPage(portal: portal, appleSignInEnabled: false),
      ),
    ),
  );
}

Future<void> submit(WidgetTester tester, String email) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), email);
  await tester.enterText(fields.at(1), 'password123');
  await tester.tap(find.byKey(const Key('login_submit_button')));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('names the area the e-mail opens instead of blaming the password',
      (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.usuario,
      authService: _RefusingAuthService(wrongPortal(const [
        PortalHint(portal: 'oficina', label: 'Oficina'),
      ])),
    );

    await submit(tester, 'oficina@test.com');

    expect(find.byKey(const Key('wrong_portal_notice')), findsOneWidget);
    expect(
      find.textContaining('e sim na Área da Oficina'),
      findsOneWidget,
    );
    expect(
      find.text('Esta conta não tem acesso a este portal.'),
      findsNothing,
      reason: 'a frase antiga era indistinguível de senha errada',
    );
  });

  testWidgets('the shortcut opens that area with the e-mail already typed',
      (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.usuario,
      authService: _RefusingAuthService(wrongPortal(const [
        PortalHint(portal: 'oficina', label: 'Oficina'),
      ])),
    );

    await submit(tester, 'oficina@test.com');
    await tester.tap(find.byKey(const Key('wrong_portal_option_oficina')));
    await tester.pumpAndSettle();

    expect(find.text(LoginPortal.oficina.title), findsOneWidget);
    expect(find.text(LoginPortal.usuario.title), findsNothing);
    expect(find.text('oficina@test.com'), findsOneWidget);
  });

  testWidgets('lists every area, in the order the API sent', (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.oficina,
      authService: _RefusingAuthService(wrongPortal(const [
        PortalHint(portal: 'usuario', label: 'Proprietário'),
        PortalHint(portal: 'lojista', label: 'Lojista'),
      ])),
    );

    await submit(tester, 'duas-contas@test.com');

    expect(find.textContaining('Ele abre estas áreas'), findsOneWidget);
    final ownerTop = tester
        .getTopLeft(find.byKey(const Key('wrong_portal_option_usuario')))
        .dy;
    final dealerTop = tester
        .getTopLeft(find.byKey(const Key('wrong_portal_option_lojista')))
        .dy;
    expect(ownerTop, lessThan(dealerTop));
  });

  testWidgets('admin is named as web-only and leads nowhere', (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.usuario,
      authService: _RefusingAuthService(wrongPortal(const [
        PortalHint(portal: 'admin', label: 'Administrador'),
      ])),
    );

    await submit(tester, 'admin@test.com');

    expect(find.text('Disponível só no site'), findsOneWidget);

    await tester.tap(find.byKey(const Key('wrong_portal_option_admin')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('wrong_portal_notice')),
      findsOneWidget,
      reason: 'tocar numa área que o app não abre não navega nem fecha',
    );
  });

  testWidgets('keeps the old message when the API sends no hint',
      (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.usuario,
      authService: _RefusingAuthService(const ApiException(
        'This account does not have access to this portal.',
        statusCode: 403,
      )),
    );

    await submit(tester, 'sem-conta@test.com');

    expect(find.byKey(const Key('wrong_portal_notice')), findsNothing);
    expect(
      find.text('Esta conta não tem acesso a este portal.'),
      findsOneWidget,
    );
  });

  testWidgets('closing the notice leaves the person where they were',
      (tester) async {
    await pumpLogin(
      tester,
      portal: LoginPortal.usuario,
      authService: _RefusingAuthService(wrongPortal(const [
        PortalHint(portal: 'oficina', label: 'Oficina'),
      ])),
    );

    await submit(tester, 'oficina@test.com');
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('wrong_portal_notice')), findsNothing);
    expect(find.text(LoginPortal.usuario.title), findsOneWidget);
  });
}
