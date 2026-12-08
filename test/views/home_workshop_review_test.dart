import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/repositories/vehicle_repository.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/services/notification_inbox.dart';
import 'package:vehicle_maintenance/services/workshop_records_inbox.dart';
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

/// Toda leitura responde vazio: a Home cai no estado "nenhum veículo", que é
/// onde os botões de escrita aparecem. As listas devolvem `[]` e o resto `{}`,
/// para o contador de notificações não reclamar da forma.
ApiService readOnlyApi() {
  final api = ApiService(baseUrl: 'http://test');

  api.dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'success': true,
            'data': options.path.contains('vehicles') ? const [] : const {},
          },
        ),
      ),
    ),
  );

  return api;
}

Future<void> pumpHome(WidgetTester tester, Map<String, dynamic> user) async {
  final api = readOnlyApi();
  final auth = AuthService(
    api,
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );
  await auth.saveUser(user);

  await tester.pumpWidget(
    MaterialApp(
      home: MultiProvider(
        providers: [
          Provider<ApiService>.value(value: api),
          Provider<AuthService>.value(value: auth),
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
        child: const HomePage(),
      ),
    ),
  );

  await tester.pumpAndSettle();
}

Map<String, dynamic> workshop({Object? status}) => {
      'id': 7,
      'name': 'Oficina Teste',
      'user_type': 'workshop',
      'workshop_id': 3,
      'workshop_status': status,
    };

final banner = find.byKey(const Key('workshop_review_banner'));
final chassisEntry = find.byKey(const Key('workshop_chassis_entry'));
final linkEntry = find.byKey(const Key('link_vehicle_entry'));
final addVehicle = find.text('Adicionar Veículo');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('oficina em análise: banner no lugar dos botões de escrita',
      (tester) async {
    await pumpHome(tester, workshop(status: 'pending'));

    expect(banner, findsOneWidget);
    expect(chassisEntry, findsNothing);
    expect(linkEntry, findsNothing);
    expect(addVehicle, findsNothing);
  });

  testWidgets('oficina recusada também não vê os botões', (tester) async {
    await pumpHome(tester, workshop(status: 'rejected'));

    expect(banner, findsOneWidget);
    expect(chassisEntry, findsNothing);
  });

  testWidgets('oficina aprovada vê a busca por chassi e o banner não aparece',
      (tester) async {
    await pumpHome(tester, workshop(status: 'approved'));

    expect(banner, findsNothing);
    expect(chassisEntry, findsOneWidget);
    expect(addVehicle, findsOneWidget);
  });

  testWidgets('conta gravada antes do campo segue com os botões',
      (tester) async {
    await pumpHome(tester, const {
      'id': 7,
      'user_type': 'workshop',
      'workshop_id': 3,
    });

    expect(banner, findsNothing);
    expect(chassisEntry, findsOneWidget);
  });

  testWidgets('proprietário não perde nada', (tester) async {
    await pumpHome(tester, const {'id': 1, 'user_type': 'user'});

    expect(banner, findsNothing);
    expect(addVehicle, findsOneWidget);
    expect(linkEntry, findsOneWidget);
    expect(chassisEntry, findsNothing, reason: 'chassi é caminho de oficina');
  });
}
