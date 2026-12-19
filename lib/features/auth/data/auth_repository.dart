import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/push.dart';
import 'models/me_model.dart';
import '../../../core/storage/token_storage.dart';

class AuthRepository {
  final Dio _dio;

  AuthRepository(ApiClient client) : _dio = client.dio;

  // ─── SMS code sign-in ────────────────────────────────────────────────────
  Options _public(String tenantSlug) => Options(
    headers: {'X-Tenant-Slug': tenantSlug},
    extra: {'publicRequest': true},
  );

  /// Sends the code. A resend passes [challengeId] and needs no human check.
  Future<({String id, int revision, int resendIn})> requestCode({
    required String phone,
    required String tenantSlug,
    String? challengeId,
    String? captchaToken,
  }) async {
    final response = await _dio.post(
      '/api/tenant/auth/login-otp/request',
      data: {
        'phone': phone,
        if (challengeId != null) 'challenge_id': challengeId,
        if (captchaToken != null) 'captcha_token': captchaToken,
      },
      options: _public(tenantSlug),
    );
    final data = response.data['data'] as Map;
    return (
      id: data['challenge_id'] as String,
      revision: (data['revision'] as num).toInt(),
      resendIn: (data['retry_after_seconds'] as num?)?.toInt() ?? 30,
    );
  }

  /// False when the number is new to the academy: it has no account to sign into.
  Future<bool> verifyCode({
    required String phone,
    required String tenantSlug,
    required String challengeId,
    required int revision,
    required String code,
  }) async {
    final response = await _dio.post(
      '/api/tenant/auth/login-otp/verify',
      data: {
        'phone': phone,
        'challenge_id': challengeId,
        'revision': revision,
        'code': code,
      },
      options: _public(tenantSlug),
    );
    final token = (response.data['data'] as Map)['access_token'] as String?;
    if (token == null) return false;
    await TokenStorage.saveSession(accessToken: token, tenantSlug: tenantSlug);
    return true;
  }

  // ─── Logout ──────────────────────────────────────────────────────────────
  Future<void> logout() async {
    // While still signed in, so the server accepts it.
    await Push.unregister(_dio);
    try {
      await _dio.post('/api/tenant/auth/logout');
    } catch (_) {
      // Ignore network errors — clear local session regardless
    } finally {
      await TokenStorage.clearSession();
    }
  }

  // Mobile More-page logout — clears local session regardless of network result.
  Future<void> mobileLogout() async {
    await Push.unregister(_dio);
    try {
      await _dio.post('/api/mobile/auth/logout');
    } catch (_) {
      // Ignore network errors — local session is always cleared
    } finally {
      await TokenStorage.clearSession();
    }
  }

  /// Emails a reset link. The server answers the same whether or not the account exists.
  Future<void> forgotPassword({required String email, required String tenantSlug}) => _dio.post(
    '/api/tenant/auth/forgot-password',
    data: {'email': email},
    options: Options(headers: {'X-Tenant-Slug': tenantSlug}, extra: {'publicRequest': true}),
  );

  Future<void> updatePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    await _dio.post(
      '/api/mobile/auth/update-password',
      data: {
        'current_password': currentPassword,
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
    );
  }

  // ─── Get current user ────────────────────────────────────────────────────
  Future<MeModel?> getCurrentUser() async {
    try {
      final response = await _dio.get('/api/mobile/auth/me');
      final me = MeModel.fromJson(
        response.data['data'] as Map<String, dynamic>,
      );
      try {
        await TokenStorage.saveIdentity(me.toJson());
      } catch (_) {
        /* Online sign-in still works if local caching is unavailable. */
      }
      return me;
    } on DioException catch (e) {
      if (e.response == null &&
          {
            DioExceptionType.connectionError,
            DioExceptionType.connectionTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.sendTimeout,
          }.contains(e.type)) {
        final cached = await TokenStorage.offlineIdentity();
        if (cached != null) return MeModel.fromJson(cached);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ─── Session restore on cold start ───────────────────────────────────────
  Future<bool> restoreSession() async {
    final hasSession = await TokenStorage.hasSession();
    if (!hasSession) return false;

    final user = await getCurrentUser();
    return user != null;
  }

  /// Called by SessionManager (timer) and AppLifecycleObserver (foreground recovery).
  /// Persists the rotated token so blacklist-enabled servers don't strand mobile
  /// on the old (now-blacklisted) token. AuthInterceptor owns 401 handling.
  Future<void> refreshToken() async {
    final response = await _dio.post('/api/tenant/auth/refresh');
    final newToken = response.data['data']['access_token'] as String?;
    if (newToken != null) {
      await TokenStorage.updateToken(newToken);
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.read(apiClientProvider));
});
