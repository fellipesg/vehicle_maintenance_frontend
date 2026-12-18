import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/models/maintenance.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/views/maintenances/maintenance_form_page.dart';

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

/// Conta de oficina real (`user_type: workshop`), para o formulário decidir por
/// `isWorkshopUser` como decide em produção.
Future<AuthService> workshopAuthService(ApiService api) async {
  final auth = AuthService(
    api,
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );

  await auth.saveUser(const {
    'id': 7,
    'name': 'Oficina Teste',
    'user_type': 'workshop',
    'workshop_id': 3,
  });

  return auth;
}

/// Responde como o backend responde a uma oficina em análise: leitura passa,
/// escrita volta 403 com a mensagem do middleware `EnsureWorkshopApproved`.
class _UnderReviewApiService extends ApiService {
  _UnderReviewApiService({required this.writeError})
      : super(baseUrl: 'http://test');

  final DioException writeError;

  @override
  Future<Response> getVehicle(String id) async => Response(
        requestOptions: RequestOptions(path: '/vehicles/$id'),
        statusCode: 200,
        data: const {
          'success': true,
          'data': {
            'id': 1,
            'license_plate': 'ABC1D23',
            'brand': 'VW',
            'model': 'Gol',
            'year': 2020,
            'current_kilometers': 50000,
          },
        },
      );

  @override
  Future<Response> getWarrantyTemplates(
    String workshopId, {
    int page = 1,
    int perPage = 100,
  }) async =>
      Response(
        requestOptions: RequestOptions(
          path: '/workshops/$workshopId/warranty-templates',
        ),
        statusCode: 200,
        data: const {'success': true, 'data': []},
      );

  @override
  Future<Response> updateMaintenance(
    String id,
    Map<String, dynamic> data,
  ) async =>
      throw writeError;
}

DioException writeDenied(Object? body) {
  final options = RequestOptions(path: '/maintenances/9');

  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: 403,
      data: body,
    ),
  );
}

Maintenance existingOrder() => Maintenance(
      id: 9,
      vehicleId: 1,
      maintenanceType: 'preventive',
      maintenanceDate: DateTime(2026, 5, 10),
      kilometers: 51000,
      serviceCategory: 'mechanical',
      items: const [],
    );

Future<void> pumpForm(WidgetTester tester, ApiService api) async {
  final auth = await workshopAuthService(api);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ApiService>.value(value: api),
        Provider<AuthService>.value(value: auth),
      ],
      child: MaterialApp(
        home: MaintenanceFormPage(
          vehicleId: 1,
          maintenance: existingOrder(),
        ),
      ),
    ),
  );

  await tester.pumpAndSettle();
}

Future<void> tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Atualizar'));
  await tester.tap(find.text('Atualizar'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('workshop under review gets the wait explained, not raw English',
      (tester) async {
    final api = _UnderReviewApiService(
      writeError: writeDenied(const {
        'success': false,
        'message': 'Your workshop is still under review. '
            'You cannot create or change records yet.',
      }),
    );

    await pumpForm(tester, api);
    await tapSave(tester);

    expect(
      find.byKey(const Key('workshop_under_review_notice')),
      findsOneWidget,
    );
    expect(find.text('Cadastro em análise'), findsOneWidget);
    expect(find.textContaining('under review'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('rejected workshop is told the answer, not asked to wait',
      (tester) async {
    // Usuário gravado sem `workshop_status` (app desatualizado ou recusa
    // depois do último /me): o formulário abre e só o 403 conta a recusa.
    final api = _UnderReviewApiService(
      writeError: writeDenied(const {
        'success': false,
        'message': 'O cadastro da sua oficina foi recusado. Fale com a '
            'equipe pelo site para entender o motivo.',
        'error_code': 'WORKSHOP_REJECTED',
      }),
    );

    await pumpForm(tester, api);
    await tapSave(tester);

    expect(find.byKey(const Key('workshop_rejected_notice')), findsOneWidget);
    expect(
      find.byKey(const Key('workshop_under_review_notice')),
      findsNothing,
    );
    expect(find.text('Cadastro recusado'), findsOneWidget);
    expect(find.textContaining('quando a equipe aprovar'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('any other 403 keeps the plain error snackbar', (tester) async {
    final api = _UnderReviewApiService(
      writeError: writeDenied(const {
        'success': false,
        'message': 'Esta OS pertence a outra oficina.',
      }),
    );

    await pumpForm(tester, api);
    await tapSave(tester);

    expect(
      find.byKey(const Key('workshop_under_review_notice')),
      findsNothing,
    );
    expect(find.text('Esta OS pertence a outra oficina.'), findsOneWidget);
  });
}
