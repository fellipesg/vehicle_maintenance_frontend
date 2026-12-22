import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/models/login_portal.dart';
import 'package:vehicle_maintenance/services/api_error.dart';

DioException dioError({
  int? statusCode,
  Object? body,
  DioExceptionType type = DioExceptionType.badResponse,
}) {
  final options = RequestOptions(path: '/maintenances');

  return DioException(
    requestOptions: options,
    type: type,
    response: statusCode == null
        ? null
        : Response(
            requestOptions: options,
            statusCode: statusCode,
            data: body,
          ),
  );
}

void main() {
  group('ApiException.from on validation responses', () {
    test('prefers errors over the generic Laravel message', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'success': false,
          'message': 'The given data was invalid.',
          'errors': {
            'kilometers': [
              'A quilometragem deve ser no mínimo 48000 km (hodômetro ou manutenção já registrada até essa data).',
            ],
          },
        },
      ));

      expect(exception.isValidation, isTrue);
      expect(exception.statusCode, 422);
      expect(exception.message, contains('no mínimo 48000 km'));
      expect(exception.message, isNot(contains('given data was invalid')));
      expect(exception.errorFor('kilometers'), contains('48000'));
    });

    test('joins one message per field', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'errors': {
            'renavam': ['O campo renavam é obrigatório.', 'segunda mensagem'],
            'license_plate': ['O campo placa já está em uso.'],
          },
        },
      ));

      expect(
        exception.message,
        'O campo renavam é obrigatório.\nO campo placa já está em uso.',
      );
      expect(exception.fieldErrors.keys,
          containsAll(['renavam', 'license_plate']));
    });

    test('keeps nested item keys addressable', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'errors': {
            'items.0.name': ['O campo nome é obrigatório.'],
          },
        },
      ));

      expect(exception.errorFor('items.0.name'), 'O campo nome é obrigatório.');
    });
  });

  group('ApiException.from on other responses', () {
    test('uses the envelope message when there is no validation', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'success': false,
          'message':
              'Cannot delete workshop because it has associated maintenances.',
        },
      ));

      expect(
        exception.message,
        'Cannot delete workshop because it has associated maintenances.',
      );
    });

    test('maps status codes with no usable body', () {
      expect(
        ApiException.from(dioError(statusCode: 401, body: null)).message,
        'Sua sessão expirou. Entre novamente.',
      );
      expect(
        ApiException.from(dioError(statusCode: 403, body: null)).message,
        'Você não tem permissão para fazer isso.',
      );
      expect(
        ApiException.from(dioError(statusCode: 429, body: null)).message,
        contains('Muitas tentativas'),
      );
      expect(
        ApiException.from(dioError(statusCode: 503, body: null)).message,
        contains('servidor falhou'),
      );
    });

    test('explains transport failures instead of leaking the Dio dump', () {
      expect(
        ApiException.from(dioError(type: DioExceptionType.connectionError))
            .message,
        contains('Sem conexão'),
      );
      expect(
        ApiException.from(dioError(type: DioExceptionType.connectionTimeout))
            .message,
        contains('demorou para responder'),
      );
    });

    test('falls back when the body carries nothing usable', () {
      final exception = ApiException.from(
        dioError(statusCode: 418, body: 'nope'),
        fallback: 'Erro ao salvar oficina',
      );

      expect(exception.message, 'Erro ao salvar oficina');
    });
  });

  group('ApiException.from on a workshop still under review', () {
    test('translates the EnsureWorkshopApproved 403 and flags the state', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Your workshop is still under review. '
              'You cannot create or change records yet.',
        },
      ));

      expect(exception.isWorkshopUnderReview, isTrue);
      expect(exception.isWorkshopRejected, isFalse);
      expect(exception.statusCode, 403);
      expect(exception.message, workshopUnderReviewMessage);
      expect(exception.message, isNot(contains('under review')));
    });

    test('keeps the generic 403 message for any other denial', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {'success': false},
      ));

      expect(exception.isWorkshopUnderReview, isFalse);
      expect(exception.message, 'Você não tem permissão para fazer isso.');
    });

    test('does not flag the state on a 403 from another rule', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Este veículo pertence a outra oficina.',
        },
      ));

      expect(exception.isWorkshopUnderReview, isFalse);
      expect(exception.message, 'Este veículo pertence a outra oficina.');
    });
  });

  group('ApiException.from on the workshop gate error_code', () {
    test('WORKSHOP_PENDING flags the wait even without the English phrase', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Qualquer outra frase.',
          'error_code': 'WORKSHOP_PENDING',
        },
      ));

      expect(exception.isWorkshopUnderReview, isTrue);
      expect(exception.isWorkshopRejected, isFalse);
      expect(exception.errorCode, 'WORKSHOP_PENDING');
      expect(exception.message, workshopUnderReviewMessage);
    });

    test('WORKSHOP_REJECTED gets its own message, never the wait', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'O cadastro da sua oficina foi recusado. Fale com a '
              'equipe pelo site para entender o motivo.',
          'error_code': 'WORKSHOP_REJECTED',
        },
      ));

      expect(exception.isWorkshopRejected, isTrue);
      expect(exception.isWorkshopUnderReview, isFalse);
      expect(exception.statusCode, 403);
      expect(exception.errorCode, 'WORKSHOP_REJECTED');
      expect(exception.message, workshopRejectedMessage);
      expect(exception.message, isNot(contains('análise')));
    });

    test('the code wins over the legacy phrase', () {
      // Se um dia o backend recusar com a frase antiga e o código novo, quem
      // manda é o código: a recusada não pode voltar a ouvir "em análise".
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Your workshop is still under review. '
              'You cannot create or change records yet.',
          'error_code': 'WORKSHOP_REJECTED',
        },
      ));

      expect(exception.isWorkshopRejected, isTrue);
      expect(exception.isWorkshopUnderReview, isFalse);
    });

    test('an unknown code does not fall back to the phrase', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Your workshop is still under review. '
              'You cannot create or change records yet.',
          'error_code': 'WORKSHOP_SUSPENDED',
        },
      ));

      expect(exception.isWorkshopUnderReview, isFalse);
      expect(exception.isWorkshopRejected, isFalse);
      expect(exception.errorCode, 'WORKSHOP_SUSPENDED');
    });

    test('the code only counts on a 403', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'success': false,
          'message': 'Dados inválidos.',
          'error_code': 'WORKSHOP_REJECTED',
        },
      ));

      expect(exception.isWorkshopRejected, isFalse);
      expect(exception.isWorkshopUnderReview, isFalse);
    });
  });

  group('ApiException.from on a store still under review', () {
    test('translates the EnsureGarageApproved 403 and flags the state', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Your store is still under review. '
              'You cannot create or change records yet.',
        },
      ));

      expect(exception.isStoreUnderReview, isTrue);
      expect(exception.isWorkshopUnderReview, isFalse);
      expect(exception.statusCode, 403);
      expect(exception.message, storeUnderReviewMessage);
      expect(exception.message, isNot(contains('under review')));
    });

    test('keeps the workshop wording for the workshop gate', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Your workshop is still under review. '
              'You cannot create or change records yet.',
        },
      ));

      expect(exception.isStoreUnderReview, isFalse);
      expect(exception.message, isNot(storeUnderReviewMessage));
    });

    test('does not flag the state on a 403 from another rule', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'Este veículo pertence a outra loja.',
        },
      ));

      expect(exception.isStoreUnderReview, isFalse);
      expect(exception.message, 'Este veículo pertence a outra loja.');
    });

    test('does not flag the state on a bare 403', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {'success': false},
      ));

      expect(exception.isStoreUnderReview, isFalse);
      expect(exception.message, 'Você não tem permissão para fazer isso.');
    });

    test('needs the 403: the same sentence on another status is not the gate',
        () {
      final exception = ApiException.from(dioError(
        statusCode: 409,
        body: const {
          'success': false,
          'message': 'Your store is still under review.',
        },
      ));

      expect(exception.isStoreUnderReview, isFalse);
    });
  });

  group('ApiException.from on the wrong-portal 403', () {
    test('reads error_code and the areas the e-mail opens', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'This account does not have access to this portal.',
          'error_code': 'WRONG_PORTAL',
          'data': {
            'portals': [
              {'portal': 'oficina', 'label': 'Oficina'},
            ],
          },
        },
      ));

      expect(exception.isWrongPortal, isTrue);
      expect(exception.errorCode, 'WRONG_PORTAL');
      expect(exception.portals.single.loginPortal, LoginPortal.oficina);
    });

    test('tolerates the 403 the API sends with no hint at all', () {
      // Sem conta nenhuma no e-mail o backend omite `error_code` e `data` de
      // propósito: uma lista vazia contaria que o endereço existe.
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'success': false,
          'message': 'This account does not have access to this portal.',
        },
      ));

      expect(exception.isWrongPortal, isFalse);
      expect(exception.errorCode, isNull);
      expect(exception.portals, isEmpty);
    });

    test('does not choke on a body without the data envelope', () {
      final exception = ApiException.from(dioError(
        statusCode: 403,
        body: const {
          'error_code': 'WRONG_PORTAL',
          'data': 'texto onde devia vir objeto',
        },
      ));

      expect(exception.isWrongPortal, isTrue);
      expect(exception.portals, isEmpty);
    });

    test('leaves error_code null on every other error', () {
      final exception = ApiException.from(dioError(
        statusCode: 422,
        body: const {
          'errors': {
            'email': ['O campo e-mail é obrigatório.']
          },
        },
      ));

      expect(exception.errorCode, isNull);
      expect(exception.isWrongPortal, isFalse);
    });
  });

  group('apiErrorMessage', () {
    test('strips the Dart Exception prefix', () {
      expect(
        apiErrorMessage(Exception('Leia e aceite os termos de uso.')),
        'Leia e aceite os termos de uso.',
      );
    });

    test('never shows a raw DioException to the user', () {
      final message = apiErrorMessage(
        DioException(
          requestOptions: RequestOptions(path: '/vehicles'),
          type: DioExceptionType.unknown,
        ),
      );

      expect(message, isNot(contains('DioException')));
      expect(message, 'Algo deu errado. Tente novamente.');
    });

    test('passes an ApiException through untouched', () {
      const original = ApiException('Placa já cadastrada.', statusCode: 422);

      expect(apiErrorMessage(original), 'Placa já cadastrada.');
      expect(ApiException.from(original), same(original));
    });
  });
}
