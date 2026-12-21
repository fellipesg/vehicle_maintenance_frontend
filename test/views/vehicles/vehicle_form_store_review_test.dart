import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vehicle_maintenance/models/vehicle.dart';
import 'package:vehicle_maintenance/services/api_service.dart';
import 'package:vehicle_maintenance/views/vehicles/vehicle_form_page.dart';

/// Responde como o backend responde a um lojista com a loja em análise: a
/// escrita volta 403 com a mensagem do middleware `EnsureGarageApproved`.
class _DeniedApiService extends ApiService {
  _DeniedApiService(this.body) : super(baseUrl: 'http://test');

  final Map<String, dynamic> body;

  @override
  Future<Response<dynamic>> getTermsOfUse() async => Response(
        requestOptions: RequestOptions(path: '/legal/terms-of-use'),
        data: const {
          'success': true,
          'data': {'content': 'Termos de teste'},
        },
        statusCode: 200,
      );

  @override
  Future<Response<dynamic>> updateVehicle(
    String id,
    Map<String, dynamic> data,
  ) async {
    final options = RequestOptions(path: '/vehicles/$id');

    throw DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response(requestOptions: options, statusCode: 403, data: body),
    );
  }
}

Vehicle _vehicle() => Vehicle(
      id: 9,
      licensePlate: 'ABC1D23',
      renavam: '12345678901',
      brand: 'VW',
      model: 'Gol',
      year: 2020,
      chassis: '9BWZZZ377VT004251',
      currentKilometers: 10000,
    );

Future<void> _pumpAndSave(WidgetTester tester, ApiService api) async {
  await tester.pumpWidget(
    Provider<ApiService>.value(
      value: api,
      child: MaterialApp(home: VehicleFormPage(vehicle: _vehicle())),
    ),
  );
  await tester.pumpAndSettle();

  await tester.ensureVisible(find.text('Atualizar'));
  await tester.tap(find.text('Atualizar'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store under review gets the wait explained, not raw English',
      (tester) async {
    await _pumpAndSave(
      tester,
      _DeniedApiService(const {
        'success': false,
        'message': 'Your store is still under review. '
            'You cannot create or change records yet.',
      }),
    );

    expect(find.byKey(const Key('store_under_review_notice')), findsOneWidget);
    expect(
        find.textContaining('Sua loja ainda está em análise'), findsOneWidget);
    expect(find.textContaining('under review'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    // O formulário continua lá, preenchido, quando o lojista fecha o aviso.
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.byType(VehicleFormPage), findsOneWidget);
    expect(find.text('ABC1D23'), findsWidgets);
  });

  testWidgets('any other 403 keeps the plain error snackbar', (tester) async {
    await _pumpAndSave(
      tester,
      _DeniedApiService(const {
        'success': false,
        'message': 'Este veículo pertence a outra conta.',
      }),
    );

    expect(find.byKey(const Key('store_under_review_notice')), findsNothing);
    expect(find.text('Este veículo pertence a outra conta.'), findsOneWidget);
  });
}
