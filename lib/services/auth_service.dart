import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/login_result.dart';
import '../models/profile_address.dart';
import '../models/workshop_review_status.dart';
import '../repositories/vehicle_repository.dart';
import 'api_error.dart';
import 'api_service.dart';
import 'auth_token_storage.dart';
import 'fcm_service.dart';
import 'maintenance_photos_feature.dart';
import 'meta_app_events.dart';

class AuthService {
  final ApiService _apiService;
  VehicleRepository? vehicleRepository;
  final AuthTokenStorage _tokenStorage;
  FcmService? _fcmService;
  final MetaAppEvents _metaAppEvents;
  static const String _legacyTokenKey = SecureAuthTokenStorage.tokenKey;
  static const String _userKey = 'user_data';

  AuthService(
    this._apiService, {
    AuthTokenStorage? tokenStorage,
    FcmService? fcmService,
    MetaAppEvents metaAppEvents = const MetaAppEvents(),
  })  : _tokenStorage = tokenStorage ?? SecureAuthTokenStorage(),
        _metaAppEvents = metaAppEvents {
    _fcmService = fcmService ?? FcmService(_apiService);
  }

  // Expose _apiService for OAuth callback handling
  ApiService get apiService => _apiService;

  String? _token;
  Map<String, dynamic>? _user;

  String? get token => _token;
  Map<String, dynamic>? get user => _user;
  bool get isAuthenticated => _token != null;

  bool get isWorkshopUser => user?['user_type'] == 'workshop';

  bool get isGarageUser => user?['user_type'] == 'garage';

  /// Loja e oficina têm endereço no cadastro da empresa, editado só na web.
  /// Em "Meus Dados" essas contas não veem nem enviam endereço.
  bool get isCompanyAccount => isGarageUser || isWorkshopUser;

  bool get isAdmin => user?['is_admin'] == true;

  /// Fotos das manutenções liberadas para esta conta (`features` do `/me`).
  bool get hasMaintenancePhotos => MaintenancePhotosFeature.isEnabledFor(user);

  /// `false` só quando o backend diz que a conta nasceu pelo Google ou pela
  /// Apple e ainda não tem senha. Campo ausente (backend antigo ou perfil salvo
  /// antes dele) conta como ter senha, que é o comportamento de sempre.
  bool get hasPassword => user?['has_password'] != false;

  bool get hasTwoFactorEnabled => user?['has_two_factor_enabled'] == true;

  /// Situação da análise do cadastro da oficina (`workshop_status` do `/me`).
  WorkshopReviewStatus get workshopReview =>
      WorkshopReviewStatus.fromUser(user);

  /// `true` quando a API vai recusar toda escrita desta oficina. Serve para
  /// avisar antes do formulário; o 403 do `EnsureWorkshopApproved` continua
  /// sendo a última linha, para a conta gravada antes deste campo existir e
  /// para a aprovação que cai enquanto a tela está aberta.
  bool get workshopWritesBlocked =>
      isWorkshopUser && workshopReview.blocksWrites;

  int? get workshopId {
    final value = user?['workshop_id'];
    if (value is int) {
      return value;
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  Future<void> _saveToken(String token) async {
    _token = token;
    await _tokenStorage.writeToken(token);
    _apiService.setAuthToken(token);
  }

  // Expose _saveToken and _saveUser for OAuth callback
  Future<void> saveToken(String token) => _saveToken(token);
  Future<void> saveUser(Map<String, dynamic> user) => _saveUser(user);

  Future<void> _saveUser(Map<String, dynamic> user) async {
    _user = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user));
    vehicleRepository?.setAdminMode(isAdmin);
  }

  Future<void> _migrateLegacyTokenIfNeeded(SharedPreferences prefs) async {
    final legacyToken = prefs.getString(_legacyTokenKey);
    if (legacyToken == null) {
      return;
    }

    await _tokenStorage.writeToken(legacyToken);
    await prefs.remove(_legacyTokenKey);
  }

  Future<void> loadStoredAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await _migrateLegacyTokenIfNeeded(prefs);

    final token = await _tokenStorage.readToken();
    final userStr = prefs.getString(_userKey);

    if (token != null) {
      _token = token;
      _apiService.setAuthToken(token);

      // Register FCM token if user is already authenticated
      _fcmService?.registerTokenAfterAuth();
    }

    if (userStr != null) {
      _user = jsonDecode(userStr);
      vehicleRepository?.setAdminMode(isAdmin);
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String password,
    String? phone,
    String? postalCode,
    String? street,
    String? number,
    String? complement,
    String? city,
    String? state,
    String? country,
  }) async {
    try {
      final response = await _apiService.dio.post(
        '/register',
        data: {
          'name': name,
          'email': email,
          'password': password,
          'password_confirmation': password,
          'phone': phone,
          'postal_code': postalCode,
          'street': street,
          'number': number,
          'complement': complement,
          'city': city,
          'state': state,
          'country': country,
        },
      );

      if (response.data['success'] == true) {
        final token = response.data['data']['token'];
        final user = response.data['data']['user'];
        await _saveToken(token);
        await _saveUser(user);

        // Register FCM token after successful registration
        _fcmService?.registerTokenAfterAuth();
        await _metaAppEvents.logCompleteRegistration();

        return true;
      }
      return false;
    } on DioException catch (e) {
      // 422 do backend traz e-mail já cadastrado, senha curta etc. em `errors`.
      throw ApiException.from(e, fallback: 'Erro ao registrar');
    }
  }

  Future<LoginResult> login(String email, String password,
      {String? portal}) async {
    try {
      final response = await _apiService.dio.post(
        '/login',
        data: {
          'email': email,
          'password': password,
          if (portal != null) 'portal': portal,
        },
      );

      return _parseAuthResponse(response.data);
    } on DioException catch (e) {
      throw ApiException.from(e, fallback: 'Erro ao fazer login');
    } catch (e) {
      throw Exception('Erro ao fazer login: $e');
    }
  }

  Future<bool> completeTwoFactorChallenge({
    required String challengeToken,
    String? code,
    String? recoveryCode,
  }) async {
    try {
      final response = await _apiService.dio.post(
        '/two-factor/challenge',
        data: {
          'challenge_token': challengeToken,
          if (code != null) 'code': code,
          if (recoveryCode != null) 'recovery_code': recoveryCode,
        },
      );

      final result = await _parseAuthResponse(response.data);
      return result is LoginSuccess;
    } on DioException catch (e) {
      throw ApiException.from(e, fallback: 'Código de verificação inválido');
    } catch (_) {
      // Fora da API (ex.: o armazenamento seguro falhou ao gravar o token): o
      // detalhe técnico não ajuda quem está no celular.
      throw const ApiException(
        'Não foi possível concluir a verificação em duas etapas. Tente novamente.',
      );
    }
  }

  Future<LoginResult> _parseAuthResponse(dynamic data) async {
    if (data is! Map) {
      return const LoginFailure();
    }

    if (data['success'] != true) {
      return const LoginFailure();
    }

    if (data['requires_two_factor'] == true) {
      final challengeToken = data['challenge_token']?.toString();
      if (challengeToken == null || challengeToken.isEmpty) {
        return const LoginFailure();
      }

      return LoginNeedsTwoFactor(challengeToken: challengeToken);
    }

    final tokenData = data['data'];
    if (tokenData is! Map || tokenData['token'] == null) {
      return const LoginFailure();
    }

    final user = tokenData['user'];
    if (user is! Map) {
      return const LoginFailure();
    }

    await _saveToken(tokenData['token'].toString());
    await _saveUser(Map<String, dynamic>.from(user));

    _fcmService?.registerTokenAfterAuth();

    return const LoginSuccess();
  }

  Future<String?> getOAuthRedirectUrl(String provider,
      {bool forceAccountSelection = false}) async {
    try {
      // Get redirect URL from backend
      final redirectResponse = await _apiService.dio.get(
        '/auth/$provider/redirect',
      );

      if (redirectResponse.data['success'] == true) {
        String redirectUrl = redirectResponse.data['data']['redirect_url'];

        // For Google OAuth, add prompt parameter to force account selection
        // This ensures users can choose a different account even if already logged in
        if (provider == 'google' && forceAccountSelection) {
          final uri = Uri.parse(redirectUrl);
          final queryParams = Map<String, String>.from(uri.queryParameters);
          queryParams['prompt'] = 'select_account';
          redirectUrl = uri.replace(queryParameters: queryParams).toString();
        }

        return redirectUrl;
      }

      // Handle error response
      if (redirectResponse.data['error_code'] == 'OAUTH_NOT_CONFIGURED') {
        throw Exception('Login com $provider não está configurado no servidor. '
            'Por favor, use o login normal com email e senha.');
      }

      return null;
    } catch (e) {
      throw Exception('Erro ao obter URL de redirecionamento: $e');
    }
  }

  Future<LoginResult> loginWithGoogle({
    required String idToken,
    String? portal,
  }) async {
    try {
      final response = await _apiService.dio.post(
        '/auth/google',
        data: {
          'id_token': idToken,
          if (portal != null) 'portal': portal,
        },
      );

      final result = await _parseAuthResponse(response.data);
      if (result is LoginFailure) {
        final message =
            response.data is Map ? response.data['message']?.toString() : null;
        throw Exception(message ?? 'Unable to authenticate with Google.');
      }

      return result;
    } on DioException catch (e) {
      // Estruturado, como na Apple: virando `Exception` de texto, o status e
      // `data.portals` se perdem, e a tela não sabe se o e-mail abre outra
      // área ou se não tem oficina nenhuma.
      throw ApiException.from(e,
          fallback: 'Unable to authenticate with Google.');
    } catch (e) {
      if (e is Exception) {
        rethrow;
      }
      throw Exception('Unable to authenticate with Google.');
    }
  }

  Future<LoginResult> loginWithApple({
    required String identityToken,
    required String rawNonce,
    String? name,
    String? portal,
  }) async {
    try {
      final response = await _apiService.dio.post(
        '/auth/apple',
        data: {
          'identity_token': identityToken,
          'nonce': rawNonce,
          if (name != null && name.isNotEmpty) 'name': name,
          if (portal != null) 'portal': portal,
        },
      );

      final result = await _parseAuthResponse(response.data);
      if (result is LoginFailure) {
        final message =
            response.data is Map ? response.data['message']?.toString() : null;
        throw Exception(message ?? 'Unable to authenticate with Apple.');
      }

      return result;
    } on DioException catch (e) {
      throw ApiException.from(e,
          fallback: 'Unable to authenticate with Apple.');
    } catch (e) {
      if (e is Exception) {
        rethrow;
      }
      throw Exception('Unable to authenticate with Apple.');
    }
  }

  Future<LoginResult> processOAuthCallback(
      String provider, Map<String, String> queryParams) async {
    try {
      // Build the callback URL with query parameters
      // Laravel Socialite needs the code parameter in the URL
      final callbackPath = '/auth/$provider/callback';
      final queryString = queryParams.entries
          .map((e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
          .join('&');
      final callbackUrl =
          queryString.isNotEmpty ? '$callbackPath?$queryString' : callbackPath;

      // Make the request to the callback endpoint
      // Note: We need to use the full URL path with query parameters
      final response = await _apiService.dio.get(callbackUrl);

      final result = await _parseAuthResponse(response.data);
      if (result is LoginFailure) {
        final message =
            response.data is Map ? response.data['message']?.toString() : null;
        throw Exception(message ?? 'Erro ao processar login');
      }

      return result;
    } catch (e) {
      throw Exception('Erro ao processar callback OAuth: $e');
    }
  }

  Future<void> logout() async {
    try {
      // Remove FCM token while the Bearer token is still valid
      await _fcmService?.removeToken();

      if (_token != null) {
        await _apiService.dio.post('/logout');
      }
    } catch (e) {
      // Continue with logout even if API call fails
    } finally {
      await _clearLocalSession();
    }
  }

  Future<void> deleteAccount({required String currentPassword}) async {
    try {
      final response =
          await _apiService.deleteAccount(currentPassword: currentPassword);
      if (response.data is! Map || response.data['success'] != true) {
        throw Exception('Não foi possível excluir a conta');
      }
    } on DioException catch (e) {
      throw ApiException.from(e, fallback: 'Não foi possível excluir a conta');
    }

    // Só depois da confirmação: errar a senha não pode desligar as notificações
    // de quem continua com a conta. No servidor, o registro já saiu junto.
    try {
      await _fcmService?.forgetToken();
    } catch (_) {
      // A conta já foi excluída; a limpeza do push não pode virar erro.
    }

    await _clearLocalSession();
  }

  /// Sessão recusada pelo backend (401). Limpa o estado local sem chamar
  /// `/logout`: o token já não vale, e a chamada só traria outro 401.
  Future<void> handleUnauthorized() async {
    if (_token == null && _user == null) {
      return;
    }

    await _clearLocalSession();
  }

  Future<void> _clearLocalSession() async {
    _token = null;
    _user = null;
    final prefs = await SharedPreferences.getInstance();
    await _tokenStorage.deleteToken();
    await prefs.remove(_legacyTokenKey);
    await prefs.remove(_userKey);
    _apiService.setAuthToken(null);
    await vehicleRepository?.clear();
  }

  Future<Map<String, dynamic>?> getCurrentUser() async {
    if (_token == null) {
      return null;
    }

    try {
      final response = await _apiService.dio.get('/me');
      if (response.data['success'] == true) {
        final user = response.data['data'];
        await _saveUser(user);
        return user;
      }
      return null;
    } catch (e) {
      return _user;
    }
  }

  /// [address] nulo deixa o endereço fora do corpo do PUT, e o que está
  /// gravado fica como está. É assim que loja e oficina salvam o perfil.
  Future<bool> updateProfile({
    required String name,
    String? phone,
    ProfileAddress? address,
  }) async {
    try {
      final response = await _apiService.updateProfile({
        'name': name,
        'phone': phone,
        if (address != null) ...address.toPayload(),
      });

      if (response.data['success'] == true) {
        await _saveUser(
            Map<String, dynamic>.from(response.data['data'] as Map));
        return true;
      }

      return false;
    } on DioException catch (e) {
      throw ApiException.from(e, fallback: 'Erro ao atualizar perfil');
    } catch (e) {
      throw Exception('Erro ao atualizar perfil: $e');
    }
  }

  Future<bool> uploadAvatar(File file) async {
    try {
      final response = await _apiService.uploadAvatar(file);

      if (response.data['success'] == true) {
        final userData = response.data['data'];
        if (userData is Map) {
          await _saveUser(Map<String, dynamic>.from(userData));
        } else if (_user != null && response.data['avatar_url'] != null) {
          final updatedUser = Map<String, dynamic>.from(_user!);
          updatedUser['avatar_url'] = response.data['avatar_url'];
          await _saveUser(updatedUser);
        }
        return true;
      }

      return false;
    } on DioException catch (e) {
      throw ApiException.from(e, fallback: 'Erro ao enviar foto');
    } catch (e) {
      throw Exception('Erro ao enviar foto: $e');
    }
  }
}
