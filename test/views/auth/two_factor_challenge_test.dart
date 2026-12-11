import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/models/login_portal.dart';
import 'package:vehicle_maintenance/models/login_result.dart';
import 'package:vehicle_maintenance/repositories/vehicle_repository.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/services/notification_inbox.dart';
import 'package:vehicle_maintenance/services/workshop_records_inbox.dart';
import 'package:vehicle_maintenance/views/auth/login_hub_page.dart';
import 'package:vehicle_maintenance/views/auth/login_page.dart';
import 'package:vehicle_maintenance/views/auth/two_factor_challenge_page.dart';
import 'package:vehicle_maintenance/views/home_page.dart';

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

/// Grava o que a tela manda para o desafio e devolve o que o teste pedir.
class _ChallengeAuthService extends AuthService {
  _ChallengeAuthService({this.onChallenge, this.loginResult})
      : super(
          ApiService(baseUrl: 'http://test'),
          tokenStorage: _FakeTokenStorage(),
          fcmService: _FakeFcmService(),
        );

  Future<bool> Function()? onChallenge;
  LoginResult? loginResult;

  final List<({String challengeToken, String? code, String? recoveryCode})>
      challenges = [];

  @override
  Future<LoginResult> login(
    String email,
    String password, {
    String? portal,
  }) async {
    return loginResult ?? const LoginSuccess();
  }

  @override
  Future<bool> completeTwoFactorChallenge({
    required String challengeToken,
    String? code,
    String? recoveryCode,
  }) async {
    challenges.add(
      (
        challengeToken: challengeToken,
        code: code,
        recoveryCode: recoveryCode,
      ),
    );

    final handler = onChallenge;
    if (handler == null) {
      return true;
    }

    return handler();
  }
}

/// A HomePage abre depois do desafio e busca os veículos ao montar.
ApiService _homeApiService() {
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

Widget _app({required Widget home, required AuthService authService}) {
  final api = _homeApiService();

  return MultiProvider(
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
    child: MaterialApp(home: home),
  );
}

Future<void> _pumpChallenge(
  WidgetTester tester,
  _ChallengeAuthService authService, {
  String challengeToken = 'challenge-abc',
}) async {
  await tester.pumpWidget(
    _app(
      home: TwoFactorChallengePage(challengeToken: challengeToken),
      authService: authService,
    ),
  );
}

/// Responde ao `/two-factor/challenge` no nível do adapter, para o erro passar
/// pelo caminho real: Dio → `ApiException.from` → AuthService → tela.
class _ChallengeAdapter implements HttpClientAdapter {
  _ChallengeAdapter(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// AuthService de verdade, com o backend respondendo [statusCode] e [body].
AuthService _realAuthService(int statusCode, Map<String, dynamic> body) {
  final api = ApiService(baseUrl: 'http://test/api/v1');
  api.dio.httpClientAdapter = _ChallengeAdapter(statusCode, body);

  return AuthService(
    api,
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );
}

/// Abre o desafio por cima de uma tela de login, como faz a LoginPage.
Future<void> _pumpChallengeOverLogin(
  WidgetTester tester,
  AuthService authService,
) async {
  await tester.pumpWidget(
    _app(
      home: const Scaffold(body: Text('tela de login')),
      authService: authService,
    ),
  );
  tester.state<NavigatorState>(find.byType(Navigator)).push(
        MaterialPageRoute(
          builder: (_) =>
              const TwoFactorChallengePage(challengeToken: 'challenge-abc'),
        ),
      );
  await tester.pumpAndSettle();
}

const _expiredBody = {
  'success': false,
  'message': 'Invalid or expired challenge token.',
};

final _confirmButton = find.widgetWithText(ElevatedButton, 'Confirmar');
final _toggleToRecovery = find.text('Usar código de recuperação');

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(_confirmButton);
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TwoFactorChallengePage com código do autenticador', () {
    testWidgets('código válido manda o token do desafio e abre a HomePage',
        (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(authService.challenges, hasLength(1));
      expect(authService.challenges.single.challengeToken, 'challenge-abc');
      expect(authService.challenges.single.code, '123456');
      expect(authService.challenges.single.recoveryCode, isNull);
      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byType(TwoFactorChallengePage), findsNothing);
    });

    testWidgets('código com menos de 6 dígitos não vai para a API',
        (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '12345');
      await _submit(tester);

      expect(find.text('Informe o código de 6 dígitos'), findsOneWidget);
      expect(authService.challenges, isEmpty);
    });

    testWidgets('campo aceita só dígitos e no máximo 6', (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '12a34 b5678');
      await tester.pump();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '123456');
    });

    testWidgets('resposta sem sucesso avisa e mantém a pessoa na tela',
        (tester) async {
      final authService = _ChallengeAuthService(onChallenge: () async => false);
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(find.text('Não foi possível verificar o código.'), findsOneWidget);
      expect(find.byType(TwoFactorChallengePage), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);
      expect(
        tester.widget<ElevatedButton>(_confirmButton).onPressed,
        isNotNull,
        reason: 'o botão volta a ficar ativo para tentar de novo',
      );
    });

    testWidgets('código errado (422 do backend) vira mensagem em português',
        (tester) async {
      final authService = _ChallengeAuthService(
        onChallenge: () async => throw const ApiException(
          'Invalid authentication code.',
          statusCode: 422,
        ),
      );
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '000000');
      await _submit(tester);

      expect(
        find.text('Código inválido ou expirado. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.textContaining('Invalid'), findsNothing);
      expect(find.byType(TwoFactorChallengePage), findsOneWidget);
    });

    testWidgets('outros erros aparecem com a mensagem da API', (tester) async {
      final authService = _ChallengeAuthService(
        onChallenge: () async => throw const ApiException(
          'Sem conexão com o servidor.',
        ),
      );
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
    });

    testWidgets('erro fora da API não mostra detalhe técnico', (tester) async {
      final authService = _ChallengeAuthService(
        onChallenge: () async => throw Exception('PlatformException(keystore)'),
      );
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(
        find.text('Não foi possível verificar o código. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.textContaining('PlatformException'), findsNothing);
    });

    testWidgets('enquanto verifica, os botões ficam travados', (tester) async {
      final pending = Completer<bool>();
      final authService =
          _ChallengeAuthService(onChallenge: () => pending.future);
      await _pumpChallenge(tester, authService);

      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(_confirmButton);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Usar código de recuperação'),
            )
            .onPressed,
        isNull,
      );

      // Um segundo toque não dispara outro desafio.
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(authService.challenges, hasLength(1));

      pending.complete(false);
      await tester.pumpAndSettle();
    });
  });

  group('TwoFactorChallengePage com código de recuperação', () {
    testWidgets('manda só o recovery_code, sem espaços nas pontas',
        (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      // Um código digitado antes de trocar o modo não pode ir junto.
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(_toggleToRecovery);
      await tester.pump();

      expect(find.text('Código de recuperação'), findsOneWidget);
      expect(
        find.text('Digite um dos seus códigos de recuperação.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextFormField), '  ABCD-EFGH  ');
      await _submit(tester);

      expect(authService.challenges, hasLength(1));
      expect(authService.challenges.single.code, isNull);
      expect(authService.challenges.single.recoveryCode, 'ABCD-EFGH');
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('código de recuperação em branco não vai para a API',
        (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      await tester.tap(_toggleToRecovery);
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), '   ');
      await _submit(tester);

      expect(find.text('Informe um código de recuperação'), findsOneWidget);
      expect(authService.challenges, isEmpty);
    });

    testWidgets('voltar para o autenticador manda o code de novo',
        (tester) async {
      final authService = _ChallengeAuthService();
      await _pumpChallenge(tester, authService);

      await tester.tap(_toggleToRecovery);
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'ABCD-EFGH');
      await tester.tap(find.text('Usar código do autenticador'));
      await tester.pump();

      await tester.enterText(find.byType(TextFormField), '654321');
      await _submit(tester);

      expect(authService.challenges.single.code, '654321');
      expect(authService.challenges.single.recoveryCode, isNull);
    });
  });

  group('TwoFactorChallengePage com a resposta real do backend', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('código errado (422) mostra a mensagem em português e fica',
        (tester) async {
      await _pumpChallengeOverLogin(
        tester,
        _realAuthService(422, {
          'success': false,
          'message': 'Invalid authentication code.',
        }),
      );

      await tester.enterText(find.byType(TextFormField), '000000');
      await _submit(tester);

      expect(
        find.text('Código inválido ou expirado. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.byType(TwoFactorChallengePage), findsOneWidget);
    });

    testWidgets('token do desafio expirado avisa e volta para o login',
        (tester) async {
      await _pumpChallengeOverLogin(
          tester, _realAuthService(422, _expiredBody));

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(
        find.text(
          'A verificação expirou. Entre de novo para receber um novo desafio.',
        ),
        findsOneWidget,
      );
      expect(find.text('Código inválido ou expirado. Tente novamente.'),
          findsNothing);
      expect(find.byType(TwoFactorChallengePage), findsNothing);
      expect(find.text('tela de login'), findsOneWidget);
    });

    testWidgets('token expirado sem rota embaixo (OAuth) abre o hub de login',
        (tester) async {
      await tester.pumpWidget(
        _app(
          home: const TwoFactorChallengePage(challengeToken: 'challenge-abc'),
          authService: _realAuthService(422, _expiredBody),
        ),
      );

      await tester.enterText(find.byType(TextFormField), '123456');
      await _submit(tester);

      expect(find.byType(TwoFactorChallengePage), findsNothing);
      expect(find.byType(LoginHubPage), findsOneWidget);
    });
  });

  testWidgets('login que pede 2FA abre o desafio com o token recebido',
      (tester) async {
    final authService = _ChallengeAuthService(
      loginResult: const LoginNeedsTwoFactor(challengeToken: 'from-login'),
    );

    await tester.pumpWidget(
      _app(
        home: const LoginPage(portal: LoginPortal.usuario),
        authService: authService,
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'user@test.com');
    await tester.enterText(fields.at(1), 'password123');
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pump();
    await tester.pumpAndSettle();

    final page = tester.widget<TwoFactorChallengePage>(
      find.byType(TwoFactorChallengePage),
    );
    expect(page.challengeToken, 'from-login');
    expect(find.byType(HomePage), findsNothing);

    await tester.enterText(find.byType(TextFormField), '123456');
    await _submit(tester);

    expect(authService.challenges.single.challengeToken, 'from-login');
    expect(find.byType(HomePage), findsOneWidget);
  });
}
