import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/models/maintenance.dart';
import 'package:vehicle_maintenance/models/maintenance_item.dart';
import 'package:vehicle_maintenance/models/warranty_template.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/services/auth_service.dart';
import 'package:vehicle_maintenance/services/auth_token_storage.dart';
import 'package:vehicle_maintenance/services/fcm_service.dart';
import 'package:vehicle_maintenance/views/maintenances/maintenance_form_page.dart';
import 'package:vehicle_maintenance/views/maintenances/maintenance_item_form_dialog.dart';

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

/// Devolve os arquivos pedidos, ou lança se [error] estiver definido.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker({this.paths = const [], this.error});

  final List<String> paths;
  final Object? error;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (error != null) {
      throw error!;
    }

    return FilePickerResult([
      for (final path in paths)
        PlatformFile(name: path.split('/').last, size: 1, path: path),
    ]);
  }
}

class _EditApiService extends ApiService {
  _EditApiService() : super(baseUrl: 'http://test');

  Map<String, dynamic>? updateData;
  final List<({int maintenanceId, String filePath})> invoices = [];

  Response<dynamic> _ok(String path, Object? data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'success': true, 'data': data},
      );

  @override
  Future<Response> getVehicle(String id) async => _ok('/vehicles/$id', {
        'id': 1,
        'license_plate': 'ABC1D23',
        'brand': 'VW',
        'model': 'Gol',
        'year': 2020,
        'current_kilometers': 50000,
      });

  @override
  Future<Response> getWarrantyTemplates(
    String workshopId, {
    int page = 1,
    int perPage = 100,
  }) async =>
      _ok('/workshops/$workshopId/warranty-templates', [
        {
          'id': 11,
          'name': 'Garantia OS',
          'duration_days': 90,
          'scope': 'order',
          'is_active': true,
        },
      ]);

  @override
  Future<Response> updateMaintenance(
    String id,
    Map<String, dynamic> data,
  ) async {
    updateData = data;

    return _ok('/maintenances/$id', {'id': int.parse(id)});
  }

  @override
  Future<Response> uploadInvoice({
    required int maintenanceId,
    required String filePath,
  }) async {
    invoices.add((maintenanceId: maintenanceId, filePath: filePath));

    return _ok('/invoices/upload', {'id': invoices.length});
  }
}

final _maintenance = Maintenance.fromJson({
  'id': 5,
  'vehicle_id': 1,
  'maintenance_type': 'preventive',
  'service_category': 'mechanical',
  'maintenance_date': '2026-01-10',
  'kilometers': 50000,
});

Future<_EditApiService> _pumpEditForm(WidgetTester tester) async {
  final api = _EditApiService();
  final auth = AuthService(
    api,
    tokenStorage: _FakeTokenStorage(),
    fcmService: _FakeFcmService(),
  );
  await auth.saveUser({
    'id': 7,
    'name': 'Oficina Teste',
    'user_type': 'workshop',
    'workshop_id': 3,
    'workshop_status': 'approved',
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ApiService>.value(value: api),
        Provider<AuthService>.value(value: auth),
      ],
      child: MaterialApp(
        home: MaintenanceFormPage(vehicleId: 1, maintenance: _maintenance),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return api;
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Sem plugin no teste: cada caso troca pelo picker de que precisa.
    FilePicker.platform = _FakeFilePicker();
  });

  group('editar OS', () {
    testWidgets('notas escolhidas na edição são anexadas depois do update',
        (tester) async {
      FilePicker.platform = _FakeFilePicker(
        paths: ['/tmp/nf-1.pdf', '/tmp/nf-2.pdf'],
      );
      final api = await _pumpEditForm(tester);

      await _tapVisible(tester, find.text('Notas Fiscais'));
      expect(find.text('Notas Fiscais (2)'), findsOneWidget);

      await _tapVisible(tester, find.text('Atualizar'));

      expect(api.updateData, isNotNull);
      expect(api.invoices, [
        (maintenanceId: 5, filePath: '/tmp/nf-1.pdf'),
        (maintenanceId: 5, filePath: '/tmp/nf-2.pdf'),
      ]);
    });

    testWidgets('sem garantia escolhida, o update não manda a chave',
        (tester) async {
      // `null` apagaria a garantia geral que a OS já tem no backend.
      final api = await _pumpEditForm(tester);

      await _tapVisible(tester, find.text('Atualizar'));

      expect(api.updateData, isNotNull);
      expect(
        api.updateData!.containsKey('general_warranty_template_id'),
        isFalse,
      );
      expect(api.invoices, isEmpty);
    });

    testWidgets('garantia geral escolhida na edição vai no update',
        (tester) async {
      final api = await _pumpEditForm(tester);

      await _tapVisible(tester, find.text('Sem garantia geral'));
      await tester.tap(find.text('Garantia OS (90 dias)').last);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.text('Atualizar'));

      expect(api.updateData!['general_warranty_template_id'], 11);
    });

    testWidgets('erro do seletor de arquivos não mostra o detalhe técnico',
        (tester) async {
      FilePicker.platform = _FakeFilePicker(
        error: PlatformException(code: 'read_external_storage_denied'),
      );
      await _pumpEditForm(tester);

      await _tapVisible(tester, find.text('Notas Fiscais'));

      expect(
        find.text('Não foi possível selecionar os arquivos.'),
        findsOneWidget,
      );
      expect(find.textContaining('PlatformException'), findsNothing);
    });
  });

  group('MaintenanceItemFormDialog: garantia do item', () {
    final offered = WarrantyTemplate.fromJson({
      'id': 21,
      'name': 'Peça',
      'duration_days': 30,
      'scope': 'item',
      'is_active': true,
    });

    MaintenanceItem itemWithTemplate(int id) => MaintenanceItem(
          name: 'Pastilha',
          quantity: 1,
          unitPrice: 10,
          totalPrice: 10,
          warrantyTemplateId: id,
        );

    Future<void> pumpDialog(WidgetTester tester, MaintenanceItem item) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MaintenanceItemFormDialog(
              item: item,
              showWarrantyTemplates: true,
              itemWarrantyTemplates: [offered],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('template que saiu da lista abre como sem garantia',
        (tester) async {
      await pumpDialog(tester, itemWithTemplate(99));

      expect(tester.takeException(), isNull);
      expect(find.text('Sem garantia'), findsOneWidget);
    });

    testWidgets('template ainda oferecido continua selecionado',
        (tester) async {
      await pumpDialog(tester, itemWithTemplate(21));

      expect(find.text('Peça (30 dias)'), findsOneWidget);
    });
  });
}
