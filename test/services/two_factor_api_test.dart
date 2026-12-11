import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/services/api_error.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';

/// Responde no nível do adapter: o Dio real monta o pedido (método, path,
/// corpo) e transforma 4xx em `DioException`, como faria contra o backend.
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];

  RequestOptions get last => requests.last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int statusCode, Map<String, dynamic> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _MemoryTokenStorage implements AuthTokenStorage {
  String? token;

  @override
  Future<void> deleteToken() async => token = null;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String value) async => token = value;
}

/// Armazenamento seguro que falha ao gravar, como no erro de keystore de alguns
/// aparelhos Android.
class _FailingTokenStorage extends _MemoryTokenStorage {
  @override
  Future<void> writeToken(String value) async =>
      throw Exception('PlatformException(keystore)');
}

class _FakeFcmService extends Fake implements FcmService {
  @override
  Future<void> removeToken() async {}

  @override
  Future<void> registerTokenAfterAuth() async {}
}

/// Resposta de login como o `SanctumMobileToken::loginResponse` do backend.
Map<String, dynamic> _loginOk(String token) => {
      'success': true,
      'message': 'Login successful',
      'data': {
        'token': token,
        'token_type': 'Bearer',
        'user': {'id': 1, 'name': 'Test User', 'email': 'user@test.com'},
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthService.completeTwoFactorChallenge', () {
    late _RecordingAdapter adapter;
    late _MemoryTokenStorage tokenStorage;
    late AuthService authService;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      adapter = _RecordingAdapter((_) => _json(200, _loginOk('verified')));
      tokenStorage = _MemoryTokenStorage();
      final apiService = ApiService(baseUrl: 'http://test/api/v1');
      apiService.dio.httpClientAdapter = adapter;
      authService = AuthService(
        apiService,
        tokenStorage: tokenStorage,
        fcmService: _FakeFcmService(),
      );
    });

    test('com código do autenticador manda challenge_token e code', () async {
      final success = await authService.completeTwoFactorChallenge(
        challengeToken: 'challenge-abc',
        code: '123456',
      );

      expect(success, isTrue);
      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/two-factor/challenge');
      expect(adapter.last.data, {
        'challenge_token': 'challenge-abc',
        'code': '123456',
      });
      expect(tokenStorage.token, 'verified');
      expect(authService.isAuthenticated, isTrue);
    });

    test('com código de recuperação manda recovery_code e não manda code',
        () async {
      final success = await authService.completeTwoFactorChallenge(
        challengeToken: 'challenge-abc',
        recoveryCode: 'ABCD-EFGH',
      );

      expect(success, isTrue);
      expect(adapter.last.data, {
        'challenge_token': 'challenge-abc',
        'recovery_code': 'ABCD-EFGH',
      });
    });

    test('código errado (422) vira ApiException e não salva token', () async {
      adapter.respond = (_) => _json(422, {
            'success': false,
            'message': 'Invalid authentication code.',
          });

      await expectLater(
        authService.completeTwoFactorChallenge(
          challengeToken: 'challenge-abc',
          code: '000000',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having(
                (e) => e.message,
                'message',
                'Invalid authentication code.',
              ),
        ),
      );
      expect(tokenStorage.token, isNull);
      expect(authService.isAuthenticated, isFalse);
    });

    test('token do desafio expirado (422) também vira ApiException', () async {
      adapter.respond = (_) => _json(422, {
            'success': false,
            'message': 'Invalid or expired challenge token.',
          });

      await expectLater(
        authService.completeTwoFactorChallenge(
          challengeToken: 'stale',
          code: '123456',
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'Invalid or expired challenge token.',
          ),
        ),
      );
      expect(tokenStorage.token, isNull);
    });

    test('falha fora da API vira ApiException em português, sem o detalhe',
        () async {
      final apiService = ApiService(baseUrl: 'http://test/api/v1');
      apiService.dio.httpClientAdapter = adapter;
      final failing = AuthService(
        apiService,
        tokenStorage: _FailingTokenStorage(),
        fcmService: _FakeFcmService(),
      );

      await expectLater(
        failing.completeTwoFactorChallenge(
          challengeToken: 'challenge-abc',
          code: '123456',
        ),
        throwsA(
          isA<ApiException>()
              .having(
                (e) => e.message,
                'message',
                'Não foi possível concluir a verificação em duas etapas. '
                    'Tente novamente.',
              )
              .having((e) => e.message, 'sem detalhe técnico',
                  isNot(contains('PlatformException'))),
        ),
      );
    });

    test('resposta 200 sem token devolve false e não autentica', () async {
      adapter.respond = (_) => _json(200, {'success': true, 'data': {}});

      final success = await authService.completeTwoFactorChallenge(
        challengeToken: 'challenge-abc',
        code: '123456',
      );

      expect(success, isFalse);
      expect(tokenStorage.token, isNull);
      expect(authService.isAuthenticated, isFalse);
    });

    test('novo pedido de 2FA na resposta não conta como login', () async {
      adapter.respond = (_) => _json(200, {
            'success': true,
            'requires_two_factor': true,
            'challenge_token': 'another',
          });

      final success = await authService.completeTwoFactorChallenge(
        challengeToken: 'challenge-abc',
        code: '123456',
      );

      expect(success, isFalse);
      expect(tokenStorage.token, isNull);
    });
  });

  // Os testes de tela (account_security_test) trocam estes métodos por um
  // fake; aqui o contrato com o backend é conferido de verdade.
  group('ApiService: segurança da conta', () {
    late _RecordingAdapter adapter;
    late ApiService api;

    setUp(() {
      adapter = _RecordingAdapter((_) => _json(200, {'success': true}));
      api = ApiService(baseUrl: 'http://test/api/v1');
      api.dio.httpClientAdapter = adapter;
    });

    test('enableTwoFactor: POST /two-factor/enable sem corpo', () async {
      await api.enableTwoFactor();

      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/two-factor/enable');
      expect(adapter.last.data, isNull);
    });

    test('confirmTwoFactor: POST /two-factor/confirm com o code', () async {
      await api.confirmTwoFactor('123456');

      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/two-factor/confirm');
      expect(adapter.last.data, {'code': '123456'});
    });

    test('disableTwoFactor: POST /two-factor/disable com senha e code',
        () async {
      await api.disableTwoFactor(password: 'secret', code: '123456');

      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/two-factor/disable');
      expect(adapter.last.data, {'password': 'secret', 'code': '123456'});
    });

    test(
        'regenerateTwoFactorRecoveryCodes: POST /two-factor/recovery-codes '
        'com senha e code', () async {
      await api.regenerateTwoFactorRecoveryCodes(
        password: 'secret',
        code: '123456',
      );

      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/two-factor/recovery-codes');
      expect(adapter.last.data, {'password': 'secret', 'code': '123456'});
    });

    test('changePassword: PUT /me/password com confirmação igual à senha nova',
        () async {
      await api.changePassword(
          currentPassword: 'old-pass', password: 'new-pass');

      expect(adapter.last.method, 'PUT');
      expect(adapter.last.path, '/me/password');
      expect(adapter.last.data, {
        'current_password': 'old-pass',
        'password': 'new-pass',
        'password_confirmation': 'new-pass',
      });
    });

    test('requestPasswordReset: POST /password/forgot com o e-mail', () async {
      await api.requestPasswordReset('user@test.com');

      expect(adapter.last.method, 'POST');
      expect(adapter.last.path, '/password/forgot');
      expect(adapter.last.data, {'email': 'user@test.com'});
    });

    test('código errado ao confirmar chega como DioException 422', () async {
      adapter.respond = (_) => _json(422, {
            'success': false,
            'message': 'Invalid authentication code.',
          });

      await expectLater(
        api.confirmTwoFactor('000000'),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            422,
          ),
        ),
      );
    });
  });
}
