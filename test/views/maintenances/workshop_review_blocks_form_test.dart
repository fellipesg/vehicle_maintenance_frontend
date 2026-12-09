import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

/// Leitura passa, como passa no backend para a oficina em análise: o portão só
/// recusa escrita, então o formulário consegue carregar o veículo e as
/// garantias antes de decidir o que mostrar.
class _ReadOnlyApiService extends ApiService {
  _ReadOnlyApiService() : super(baseUrl: 'http://test');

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
}

Future<AuthService> accountWith(
  ApiService api,
  Map<String, dynamic> user,
) async {
  final auth = AuthService(
    api,
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );

  await auth.saveUser(user);

  return auth;
}

Map<String, dynamic> workshop({Object? status}) => {
      'id': 7,
      'name': 'Oficina Teste',
      'user_type': 'workshop',
      'workshop_id': 3,
      'workshop_status': status,
    };

Future<void> pumpForm(WidgetTester tester, Map<String, dynamic> user) async {
  final api = _ReadOnlyApiService();
  final auth = await accountWith(api, user);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ApiService>.value(value: api),
        Provider<AuthService>.value(value: auth),
      ],
      child: const MaterialApp(home: MaintenanceFormPage(vehicleId: 1)),
    ),
  );

  await tester.pumpAndSettle();
}

final formField = find.text('Tipo de Manutenção *');
final blocked = find.byKey(const Key('maintenance_form_blocked_by_review'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('em análise: explica no lugar do formulário, não depois dele',
      (tester) async {
    await pumpForm(tester, workshop(status: 'pending'));

    expect(blocked, findsOneWidget);
    expect(formField, findsNothing);
    expect(find.text('Oficina em análise'), findsOneWidget);
  });

  testWidgets('recusada: também não abre o formulário', (tester) async {
    // O portão é o mesmo — o middleware libera só a oficina aprovada —, mas o
    // texto não promete uma espera que não existe.
    await pumpForm(tester, workshop(status: 'rejected'));

    expect(blocked, findsOneWidget);
    expect(find.text('Cadastro recusado'), findsOneWidget);
  });

  testWidgets('aprovada abre a OS normalmente', (tester) async {
    await pumpForm(tester, workshop(status: 'approved'));

    expect(blocked, findsNothing);
    expect(formField, findsOneWidget);
  });

  testWidgets('conta gravada antes do campo abre a OS', (tester) async {
    // Sem `workshop_status` o app não sabe, e barrar aqui tiraria o recurso de
    // uma oficina aprovada que ainda não refez o /me. Quem resolve esse caso é
    // o 403 reativo, coberto em workshop_under_review_test.dart.
    await pumpForm(tester, const {
      'id': 7,
      'user_type': 'workshop',
      'workshop_id': 3,
    });

    expect(blocked, findsNothing);
    expect(formField, findsOneWidget);
  });

  testWidgets('proprietário não é afetado', (tester) async {
    await pumpForm(tester, const {'id': 1, 'user_type': 'user'});

    expect(blocked, findsNothing);
    expect(formField, findsOneWidget);
  });
}
