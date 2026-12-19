import 'package:dio/dio.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/quizzes/data/models/quiz_analytics_model.dart';
import 'package:edveo/features/quizzes/data/models/quiz_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class QuizRepository {
  final Dio _dio;

  QuizRepository(ApiClient client) : _dio = client.dio;

  /// Fetches the teacher's quiz list (15 per page, newest first).
  /// [status] is one of: active | draft | inactive | closed. Null = all.
  Future<({List<QuizModel> items, int total, int currentPage, int lastPage})>
      fetchQuizList({
    String? search,
    String? status,
    int page = 1,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/mobile/standalone-teacher/quizzes',
      queryParameters: {
        if (search != null && search.isNotEmpty) 'search': search,
        if (status != null) 'status': status,
        'page': page,
      },
    );

    final body = response.data!;
    final items = (body['data'] as List<dynamic>)
        .map((e) => QuizModel.fromJson(e as Map<String, dynamic>))
        .toList();
    final meta = body['meta'] as Map<String, dynamic>;

    return (
      items:       items,
      total:       meta['total'] as int,
      currentPage: meta['current_page'] as int,
      lastPage:    meta['last_page'] as int,
    );
  }

  /// Fetches analytics summary + student insights for a quiz.
  Future<QuizAnalyticsModel> fetchAnalytics(int quizId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/mobile/standalone-teacher/quizzes/$quizId/analytics',
    );
    final body = response.data!;
    return QuizAnalyticsModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  /// Fetches paginated question breakdown for a quiz.
  Future<QuizQuestionsPage> fetchAnalyticsQuestions(
    int quizId, {
    int page = 1,
    int perPage = 20,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/mobile/standalone-teacher/quizzes/$quizId/analytics/questions',
      queryParameters: {'page': page, 'per_page': perPage},
    );
    final body = response.data!;
    return QuizQuestionsPage.fromJson(body['data'] as Map<String, dynamic>);
  }
}

/// What a teacher can do to a quiz from the list, by its status — the backend's QuizStatus
/// transitions (draft/inactive → active, active → inactive or closed, closed → active).
enum QuizAction {
  /// Opens the question editor; no server call of its own.
  edit('Edit questions & settings', null),
  publish('Publish', 'active'),
  unpublish('Unpublish', 'inactive'),
  close('Close to new attempts', null),
  reopen('Reopen', 'active'),
  duplicate('Duplicate', null);

  const QuizAction(this.label, this.status);
  final String label;

  /// The status it sets through PATCH /status; null for its own route.
  final String? status;
}

List<QuizAction> quizActions(String status) => [
      if (status != 'archived') QuizAction.edit,
      ...switch (status) {
        'draft' || 'inactive' => [QuizAction.publish],
        'active' => [QuizAction.unpublish, QuizAction.close],
        'closed' => [QuizAction.reopen],
        _ => const <QuizAction>[],
      },
      if (status != 'archived') QuizAction.duplicate,
    ];

/// Publish, close and duplicate, on the website's routes (`/api/tenant/quizzes`): `quiz.publish`
/// for status and close, `quiz.create` for duplicate. The server checks a quiz is ready to publish.
extension QuizActionsApi on QuizRepository {
  /// The new quiz's id for a duplicate, else null.
  Future<int?> run(int quizId, QuizAction action) async {
    switch (action) {
      case QuizAction.edit:
        return null;
      case QuizAction.close:
        await _dio.post<Object?>('/api/tenant/quizzes/$quizId/close');
        return null;
      case QuizAction.duplicate:
        final r = await _dio.post<Map<String, dynamic>>('/api/tenant/quizzes/$quizId/duplicate');
        final id = (r.data?['data'] as Map?)?['id'];
        return id is int ? id : int.tryParse('$id');
      default:
        await _dio.patch<Object?>('/api/tenant/quizzes/$quizId/status', data: {'status': action.status});
        return null;
    }
  }
}

final quizRepositoryProvider = Provider<QuizRepository>((ref) {
  return QuizRepository(ref.read(apiClientProvider));
});
