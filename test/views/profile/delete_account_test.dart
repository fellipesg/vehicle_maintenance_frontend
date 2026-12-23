import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/theme/theme_controller.dart';
import 'package:vehicle_maintenance/views/auth/login_hub_page.dart';
import 'package:vehicle_maintenance/views/profile/settings_page.dart';

const _passwordField = Key('delete_account_password_field');
const _submit = Key('delete_account_submit');
const _emailLink = Key('delete_account_email_link');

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
  Future<void> forgetToken() async {}
}

/// Só o DELETE /me é simulado; o AuthService é o de verdade, para o teste
/// cobrir do diálogo até o corpo que sai pelo Dio.
class _Harness {
  _Harness() {
    api = ApiService(baseUrl: 'http://test');
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path != '/me' || options.method != 'DELETE') {
            handler.reject(DioException(requestOptions: options));
            return;
          }

          bodies.add(options.data);
          await gate?.future;

          final response = Response<dynamic>(
            requestOptions: options,
            statusCode: status,
            data: body,
          );
          if (status == 200) {
            handler.resolve(response);
          } else {
            handler.reject(
              DioException(
                requestOptions: options,
                response: response,
                type: DioExceptionType.badResponse,
              ),
            );
          }
        },
      ),
    );
    auth = AuthService(
      api,
      tokenStorage: _FakeTokenStorage(),
      fcmService: _FakeFcmService(),
    );
  }

  late final ApiService api;
  late final AuthService auth;

  int status = 200;
  Map<String, dynamic> body = {'success': true};
  Completer<void>? gate;

  final List<dynamic> bodies = [];
  final List<Uri> opened = [];
  Future<bool> Function() openResult = () async => true;

  Future<void> openDialog(
    WidgetTester tester, {
    Map<String, dynamic> user = const {'has_password': true},
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await auth.saveToken('token');
    await auth.saveUser({'email': 'owner@test.com', ...user});

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeController>(
            create: (_) => ThemeController(initialMode: ThemeMode.light),
          ),
          Provider<ApiService>.value(value: api),
          Provider<AuthService>.value(value: auth),
        ],
        child: MaterialApp(
          home: SettingsPage(
            openUrl: (uri) {
              opened.add(uri);
              return openResult();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Excluir conta'));
    await tester.tap(find.text('Excluir conta'));
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('senha certa exclui a conta e volta para a entrada',
      (tester) async {
    final harness = _Harness();
    await harness.openDialog(tester);

    await tester.enterText(find.byKey(_passwordField), 'minha-senha');
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(harness.bodies, [
      {'current_password': 'minha-senha'},
    ]);
    expect(harness.auth.isAuthenticated, isFalse);
    expect(find.byType(LoginHubPage), findsOneWidget);
  });

  testWidgets('senha errada mostra o erro no campo e deixa tentar de novo',
      (tester) async {
    final harness = _Harness()
      ..status = 422
      ..body = {
        'message': 'The given data was invalid.',
        'errors': {
          'current_password': ['A senha atual não confere.'],
        },
      };
    await harness.openDialog(tester);

    await tester.enterText(find.byKey(_passwordField), 'chute');
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byKey(_passwordField));
    expect(field.decoration?.errorText, 'A senha atual não confere.');
    expect(harness.auth.isAuthenticated, isTrue);

    harness
      ..status = 200
      ..body = {'success': true};
    await tester.enterText(find.byKey(_passwordField), 'minha-senha');
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(find.byType(LoginHubPage), findsOneWidget);
  });

  testWidgets('senha vazia não chama a API', (tester) async {
    final harness = _Harness();
    await harness.openDialog(tester);

    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(find.text('Informe sua senha'), findsOneWidget);
    expect(harness.bodies, isEmpty);
  });

  testWidgets('erro que não é da senha aparece fora do campo', (tester) async {
    final harness = _Harness()
      ..status = 500
      ..body = {};
    await harness.openDialog(tester);

    await tester.enterText(find.byKey(_passwordField), 'minha-senha');
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete_account_error')), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(_passwordField));
    expect(field.decoration?.errorText, isNull);
    expect(harness.auth.isAuthenticated, isTrue);
  });

  testWidgets('voltar não fecha o diálogo durante a exclusão', (tester) async {
    final harness = _Harness()..gate = Completer<void>();
    await harness.openDialog(tester);

    await tester.enterText(find.byKey(_passwordField), 'minha-senha');
    await tester.tap(find.byKey(_submit));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(AlertDialog), findsOneWidget);

    harness.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(LoginHubPage), findsOneWidget);
  });

  testWidgets('conta sem senha vai para o link por e-mail', (tester) async {
    final harness = _Harness();
    await harness.openDialog(tester, user: {'has_password': false});

    expect(find.byKey(_passwordField), findsNothing);
    expect(find.byKey(_submit), findsNothing);

    await tester.tap(find.byKey(_emailLink));
    await tester.pumpAndSettle();

    expect(
        harness.opened, [Uri.parse('https://revisalog.com.br/excluir-conta')]);
    expect(harness.bodies, isEmpty);
    expect(find.byType(SettingsPage), findsOneWidget);
  });

  testWidgets('quem não sabe a senha também chega ao link', (tester) async {
    final harness = _Harness();
    await harness.openDialog(tester);

    await tester.tap(find.byKey(_emailLink));
    await tester.pumpAndSettle();

    expect(
        harness.opened, [Uri.parse('https://revisalog.com.br/excluir-conta')]);
    expect(harness.bodies, isEmpty);
  });

  for (final (name, result) in <(String, Future<bool> Function())>[
    ('recusa', () async => false),
    ('falha', () async => throw Exception('sem navegador')),
  ]) {
    testWidgets('mostra o endereço quando o navegador $name', (tester) async {
      final harness = _Harness()..openResult = result;
      await harness.openDialog(tester, user: {'has_password': false});

      await tester.tap(find.byKey(_emailLink));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('https://revisalog.com.br/excluir-conta'),
        findsOneWidget,
      );
    });
  }
}
