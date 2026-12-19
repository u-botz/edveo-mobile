import 'package:dio/dio.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// AI questions, as the website's Generate with AI (/api/tenant/quiz/{id}/ai/…): the AI writes
// multiple-choice drafts from a topic or pasted text; a teacher approves each into the quiz or
// rejects it. Scanned papers, knowledge-base documents and written-answer drafts stay on the website.

/// Same rule as the website (and the server's route guards).
/// A profile without the module list (saved by an older app) hides it rather than meeting a 403.
bool canUseAi(MeModel? me, String quizStatus) =>
    me != null &&
    me.entitledModules != null &&
    (quizStatus == 'draft' || quizStatus == 'inactive') &&
    me.hasModule('feature.ai.question_generation') &&
    me.hasModule('feature.quiz.course_bound') &&
    me.hasCapability('ai:generate_questions');

/// The server's limits (CreateQuestionGenerationJobRequest).
const maxAiQuestions = 20;
const maxAiSourceChars = 10000;

/// The generation request: a topic name, or pasted text to write questions from.
Map<String, Object> aiJobBody({required bool topic, required String source, required int count}) => {
      'source_type': topic ? 'topic_name' : 'text_paste',
      'source_content': source.trim(),
      'requested_count': count.clamp(1, maxAiQuestions),
      'question_mix': 'mcq',
    };

class AiJob {
  AiJob.fromJson(Map<String, dynamic> j)
      : status = J.str(j['status']),
        made = J.intOrNull(j['questions_generated']),
        error = J.strOrNull(j['error_message']);

  /// queued · processing · completed · failed · cancelled (awaiting_selection is scans only)
  final String status;
  final int? made;
  final String? error;

  bool get done => status == 'completed' || status == 'failed' || status == 'cancelled';
}

class AiDraft {
  AiDraft.fromJson(Map<String, dynamic> j)
      : id = J.integer(j['id']),
        text = J.str(j['question_text']),
        options = [for (final k in const ['option_a', 'option_b', 'option_c', 'option_d']) J.str(j[k])],
        correct = J.integer(j['correct_option_index']),
        explanation = J.strOrNull(j['explanation']),
        difficulty = J.str(j['difficulty']),
        written = J.str(j['question_type']) == 'descriptive';

  final int id;
  final String text;

  /// A–D; [correct] is 0-based.
  final List<String> options;
  final int correct;
  final String? explanation;
  final String difficulty;

  /// A written-answer draft (made on the website); its model answer is [explanation].
  final bool written;
}

class AiQuestionsApi {
  AiQuestionsApi(this._dio);
  final Dio _dio;

  String _base(int quizId) => '/api/tenant/quiz/$quizId/ai';

  Future<int> start(int quizId, Map<String, Object> body) async => J.integer(
      J.map(J.map((await _dio.post<Object?>('${_base(quizId)}/generation-jobs', data: body)).data)['data'])['job_id']);

  Future<AiJob> job(int quizId, int jobId) async =>
      AiJob.fromJson(J.map(J.map((await _dio.get<Object?>('${_base(quizId)}/generation-jobs/$jobId')).data)['data']));

  /// Every draft still waiting for review (20 a page on the server).
  Future<List<AiDraft>> pending(int quizId) async {
    final all = <AiDraft>[];
    for (var page = 1; page <= 10; page++) {
      final body = J.map((await _dio.get<Object?>('${_base(quizId)}/drafts',
              queryParameters: {'status': 'pending_review', 'page': page}))
          .data);
      all.addAll(J.list(body['data']).map(AiDraft.fromJson));
      final meta = J.map(body['meta']);
      if (page >= (J.intOrNull(meta['last_page']) ?? 1)) break;
    }
    return all;
  }

  /// The server picks the section, as when the website approves without choosing one.
  Future<void> approve(int quizId, int draftId) => _dio.post<Object?>('${_base(quizId)}/drafts/$draftId/approve');

  Future<void> reject(int quizId, int draftId, [String? reason]) => _dio.post<Object?>(
      '${_base(quizId)}/drafts/$draftId/reject',
      data: {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()});

  Future<int> approveAll(int quizId, List<int> ids) async => J.integer(J.map(J.map((await _dio.post<Object?>(
              '${_base(quizId)}/drafts/bulk-approve',
              data: {'draft_ids': ids}))
          .data)['data'])['approved_count']);
}

final aiQuestionsApiProvider = Provider<AiQuestionsApi>((ref) => AiQuestionsApi(ref.read(studentDioProvider)));
