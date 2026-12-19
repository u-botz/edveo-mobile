import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/token_storage.dart';
import '../../auth/data/auth_repository.dart';

class EducatorOnboardingStep {
  const EducatorOnboardingStep(this.data);
  final Map<String, dynamic> data;
  String get status => data['status'] as String? ?? '';
  String get token => data['signup_token'] as String? ?? '';
  List<Map<String, dynamic>> rows(String key) => (data[key] as List? ?? [])
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
}

class EducatorOnboardingRepository {
  EducatorOnboardingRepository(this.dio);
  final Dio dio;
  final _public = Options(extra: {'publicRequest': true});

  /// Sends the code. A resend passes [challengeId] and needs no human check.
  Future<({String id, int revision, int resendIn})> requestCode({
    required String phone,
    String? challengeId,
    String? captchaToken,
  }) async {
    final response = await dio.post(
      '/api/mobile/educator-onboarding/code',
      data: {
        'phone': phone,
        if (challengeId != null) 'challenge_id': challengeId,
        if (captchaToken != null) 'captcha_token': captchaToken,
      },
      options: _public,
    );
    final data = response.data['data'] as Map;
    return (
      id: data['challenge_id'] as String,
      revision: (data['revision'] as num).toInt(),
      resendIn: (data['retry_after_seconds'] as num?)?.toInt() ?? 30,
    );
  }

  Future<EducatorOnboardingStep> start({
    required String phone,
    required String challengeId,
    required int revision,
    required String code,
  }) => _post('start', {
    'phone': phone,
    'challenge_id': challengeId,
    'revision': revision,
    'code': code,
  });

  Future<EducatorOnboardingStep> complete({
    required String token,
    String? name,
    String? email,
    String? persona,
    String? workspaceSlug,
  }) => _post('complete', {
    'signup_token': token,
    if (name != null) 'name': name,
    if (email != null) 'email': email,
    if (persona != null) 'persona': persona,
    if (workspaceSlug != null) 'workspace_slug': workspaceSlug,
  });

  Future<EducatorOnboardingStep> _post(
    String action,
    Map<String, dynamic> body,
  ) async {
    final response = await dio.post(
      '/api/mobile/educator-onboarding/$action',
      data: body,
      options: _public,
    );
    final raw = response.data;
    if (raw is! Map || raw['data'] is! Map) {
      throw const FormatException(
        'Could not finish account setup. Please try again.',
      );
    }
    final step = EducatorOnboardingStep(
      Map<String, dynamic>.from(raw['data'] as Map),
    );
    if (step.status == 'authenticated') {
      final accessToken = step.data['access_token'];
      final slug = step.data['tenant_slug'];
      if (accessToken is! String ||
          accessToken.isEmpty ||
          slug is! String ||
          slug.isEmpty) {
        throw const FormatException(
          'Your workspace is ready. Please sign in again.',
        );
      }
      await TokenStorage.saveSession(
        accessToken: accessToken,
        tenantSlug: slug,
      );
    } else if (!{
          'profile_required',
          'workspace_required',
        }.contains(step.status) ||
        step.token.isEmpty) {
      throw const FormatException(
        'Could not start account setup. Please try again.',
      );
    }
    return step;
  }
}

final educatorOnboardingRepositoryProvider =
    Provider<EducatorOnboardingRepository>(
      (ref) => EducatorOnboardingRepository(ref.read(apiClientProvider).dio),
    );
