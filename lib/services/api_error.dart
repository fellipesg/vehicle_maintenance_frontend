import 'package:dio/dio.dart';

import '../models/portal_hint.dart';

/// Erro da API já traduzido para uma mensagem que pode ir direto para a tela.
///
/// O backend responde no envelope `{success, message, errors}` e valida em pt_BR,
/// então as mensagens de `errors` já estão prontas para o usuário — é delas que
/// vêm avisos como "A quilometragem deve ser no mínimo 48000 km".
class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode,
    this.fieldErrors = const {},
    this.isWorkshopUnderReview = false,
    this.isWorkshopRejected = false,
    this.isStoreUnderReview = false,
    this.errorCode,
    this.portals = const [],
  });

  final String message;
  final int? statusCode;

  /// `true` no 403 que o middleware `EnsureWorkshopApproved` devolve enquanto a
  /// oficina está em análise: a conta entrou e lê tudo, mas nenhuma escrita
  /// passa até a equipe aprovar o cadastro. É um estado conhecido da conta, não
  /// falta de permissão nem erro de rede, então a tela pode explicar a espera
  /// em vez de só mostrar o erro.
  final bool isWorkshopUnderReview;

  /// `true` no 403 do mesmo `EnsureWorkshopApproved` quando a equipe já
  /// **recusou** o cadastro (`error_code: WORKSHOP_REJECTED`). O portão é o
  /// mesmo do [isWorkshopUnderReview], mas dizer "em análise" aqui seria
  /// mentira: não há espera, há uma resposta. Os dois nunca vêm `true` juntos.
  final bool isWorkshopRejected;

  /// `true` no 403 que o middleware `EnsureGarageApproved` devolve enquanto a
  /// loja do lojista está em análise. Mesmo portão da oficina: lê tudo, não
  /// escreve nada (veículo, manutenção, perfil) até a equipe aprovar.
  final bool isStoreUnderReview;

  /// `error_code` do corpo, quando o backend manda um: `WRONG_PORTAL` no
  /// login, `WORKSHOP_PENDING` e `WORKSHOP_REJECTED` no portão da oficina.
  final String? errorCode;

  /// Áreas que o e-mail tentado abre de verdade (`data.portals` do 403
  /// `WRONG_PORTAL`), na ordem do hub. Vazio quando o backend não contou — ele
  /// omite a dica de propósito para e-mail sem conta nenhuma, para a resposta
  /// não revelar se o endereço existe.
  final List<PortalHint> portals;

  /// 403 de área errada: a senha está certa, a conta existe, mas não neste
  /// portal. Sem isso a tela mostrava a mesma frase de credencial inválida.
  bool get isWrongPortal => errorCode == 'WRONG_PORTAL';

  /// Erros por campo, como o backend devolve em `errors` (ex.: `kilometers`,
  /// `items.0.name`). Vazio quando a resposta não trouxe validação.
  final Map<String, List<String>> fieldErrors;

  bool get isValidation => statusCode == 422;

  bool get isUnauthorized => statusCode == 401;

  /// Primeira mensagem do campo, se o backend reclamou dele.
  String? errorFor(String field) {
    final messages = fieldErrors[field];
    return (messages == null || messages.isEmpty) ? null : messages.first;
  }

  /// Converte qualquer erro em `ApiException`, preservando `fieldErrors`.
  factory ApiException.from(Object? error, {String? fallback}) {
    if (error is ApiException) {
      return error;
    }

    if (error is DioException) {
      return _fromDio(error, fallback: fallback);
    }

    final raw = _stripExceptionPrefix(error?.toString());

    return ApiException(raw ?? fallback ?? _genericFallback);
  }

  @override
  String toString() => message;
}

/// Mensagem pronta para `SnackBar` a partir de qualquer erro capturado.
String apiErrorMessage(Object? error, {String? fallback}) =>
    ApiException.from(error, fallback: fallback).message;

const String _genericFallback = 'Algo deu errado. Tente novamente.';

/// Oficina recém-cadastrada fica em análise até a equipe aprovar. Nesse estado
/// o backend libera a leitura e recusa toda escrita com 403 e uma mensagem em
/// inglês. Traduzir aqui cobre de uma vez toda tela de escrita da oficina (OS,
/// veículo por chassi, perfil, convite ao proprietário). A loja do lojista
/// passa pelo mesmo portão, com a frase própria em [storeUnderReviewMessage].
const String workshopUnderReviewMessage =
    'Sua oficina ainda está em análise. Você poderá registrar OS e cadastrar '
    'veículos quando a equipe aprovar o cadastro.';

/// Oficina cujo cadastro a equipe recusou. O backend manda uma frase própria
/// em pt-BR, mas o texto fica aqui para o diálogo falar a mesma língua de
/// `WorkshopReviewStatus.rejected` ("Minha oficina" na web).
const String workshopRejectedMessage =
    'O cadastro desta oficina foi recusado. Você não pode registrar OS nem '
    'cadastrar veículos. Fale com a equipe pelo site para entender o motivo.';

const String _workshopPendingCode = 'WORKSHOP_PENDING';
const String _workshopRejectedCode = 'WORKSHOP_REJECTED';

/// Loja recém-cadastrada fica em análise do mesmo jeito: o
/// `EnsureGarageApproved` libera a leitura e recusa toda escrita com 403 e uma
/// mensagem em inglês. O lojista já entra pelo app, então sem isto ele via
/// "Your store is still under review..." ao salvar um veículo ou manutenção.
const String storeUnderReviewMessage =
    'Sua loja ainda está em análise. Você poderá cadastrar e alterar veículos '
    'e manutenções quando a equipe aprovar o cadastro.';

ApiException _fromDio(DioException error, {String? fallback}) {
  final status = error.response?.statusCode;
  final data = error.response?.data;
  final errorCode = _errorCodeFrom(data);

  if (status == 403 && errorCode == _workshopRejectedCode) {
    return const ApiException(
      workshopRejectedMessage,
      statusCode: 403,
      isWorkshopRejected: true,
      errorCode: _workshopRejectedCode,
    );
  }

  if (_isWorkshopUnderReview(status, data, errorCode)) {
    return ApiException(
      workshopUnderReviewMessage,
      statusCode: 403,
      isWorkshopUnderReview: true,
      errorCode: errorCode,
    );
  }

  if (_isStoreUnderReview(status, error.response?.data)) {
    return const ApiException(
      storeUnderReviewMessage,
      statusCode: 403,
      isStoreUnderReview: true,
    );
  }

  final fieldErrors = _fieldErrorsFrom(error.response?.data);

  final message = _messageFromBody(error.response?.data, fieldErrors) ??
      _messageFromType(error) ??
      _messageFromStatus(status) ??
      fallback ??
      _genericFallback;

  return ApiException(
    message,
    statusCode: status,
    fieldErrors: fieldErrors,
    errorCode: errorCode,
    portals: _portalsFrom(error.response?.data),
  );
}

String? _errorCodeFrom(dynamic data) {
  if (data is! Map) {
    return null;
  }

  final code = data['error_code'];

  return (code is String && code.trim().isNotEmpty) ? code.trim() : null;
}

List<PortalHint> _portalsFrom(dynamic data) {
  if (data is! Map) {
    return const [];
  }

  final payload = data['data'];

  return payload is Map ? PortalHint.listFrom(payload['portals']) : const [];
}

/// O `error_code` decide quando vem. A frase do middleware fica só de reserva,
/// para backend anterior ao código — e só quando não veio código nenhum, para
/// um `WORKSHOP_REJECTED` (ou código que esta versão não conhece) nunca virar
/// "em análise". Não basta o 403: o mesmo status cobre "Você não tem
/// permissão para fazer isso", que não é espera de aprovação.
bool _isWorkshopUnderReview(int? status, dynamic data, String? errorCode) {
  if (status != 403) {
    return false;
  }

  if (errorCode != null) {
    return errorCode == _workshopPendingCode;
  }

  if (data is! Map) {
    return false;
  }

  final message = data['message'];

  return message is String &&
      message.toLowerCase().contains('workshop is still under review');
}

/// Mesmo critério de [_isWorkshopUnderReview], com a frase do
/// `EnsureGarageApproved`.
bool _isStoreUnderReview(int? status, dynamic data) {
  if (status != 403 || data is! Map) {
    return false;
  }

  final message = data['message'];

  return message is String &&
      message.toLowerCase().contains('store is still under review');
}

Map<String, List<String>> _fieldErrorsFrom(dynamic data) {
  if (data is! Map) {
    return const {};
  }

  final errors = data['errors'];
  if (errors is! Map) {
    return const {};
  }

  final parsed = <String, List<String>>{};

  for (final entry in errors.entries) {
    final messages = entry.value;
    final list = messages is List
        ? messages.map((m) => m.toString()).where((m) => m.isNotEmpty).toList()
        : <String>[
            if (messages != null && messages.toString().isNotEmpty)
              messages.toString(),
          ];

    if (list.isNotEmpty) {
      parsed[entry.key.toString()] = list;
    }
  }

  return parsed;
}

/// `errors` vem antes de `message` de propósito: num 422 o `message` é o
/// "The given data was invalid." genérico do Laravel, enquanto `errors` traz o
/// motivo real em pt_BR.
String? _messageFromBody(dynamic data, Map<String, List<String>> fieldErrors) {
  if (fieldErrors.isNotEmpty) {
    return fieldErrors.values.map((messages) => messages.first).join('\n');
  }

  if (data is! Map) {
    return null;
  }

  final message = data['message'];
  if (message is String && message.trim().isNotEmpty) {
    return message.trim();
  }

  return null;
}

String? _messageFromType(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return 'O servidor demorou para responder. Tente novamente.';
    case DioExceptionType.connectionError:
      return 'Sem conexão com o servidor. Verifique sua internet e tente novamente.';
    case DioExceptionType.badCertificate:
      return 'Não foi possível validar o certificado do servidor.';
    case DioExceptionType.cancel:
      return 'Operação cancelada.';
    case DioExceptionType.badResponse:
    case DioExceptionType.unknown:
      return null;
  }
}

String? _messageFromStatus(int? status) {
  if (status == null) {
    return null;
  }

  if (status >= 500) {
    return 'O servidor falhou ao processar o pedido. Tente novamente em instantes.';
  }

  return switch (status) {
    401 => 'Sua sessão expirou. Entre novamente.',
    403 => 'Você não tem permissão para fazer isso.',
    404 => 'Registro não encontrado.',
    413 => 'Arquivo muito grande. Envie um arquivo menor.',
    429 =>
      'Muitas tentativas em pouco tempo. Aguarde um instante e tente de novo.',
    _ => null,
  };
}

/// Mensagens lançadas como `Exception('...')` chegam aqui com o prefixo do Dart.
/// Um dump de `DioException` não serve para o usuário, então cai no fallback.
String? _stripExceptionPrefix(String? raw) {
  if (raw == null) {
    return null;
  }

  final cleaned = raw.replaceFirst('Exception: ', '').trim();

  if (cleaned.isEmpty || cleaned.startsWith('DioException')) {
    return null;
  }

  return cleaned;
}
