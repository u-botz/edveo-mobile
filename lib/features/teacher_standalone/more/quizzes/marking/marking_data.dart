import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// The website's marking drawer (frontend quiz-grading-drawer.tsx) on the same routes:
// GET /api/tenant/quizzes/{id}/grading-queue (quiz.view), POST .../grade/{responseId} (quiz.edit).

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _numOrNull(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
List<String> _strings(Object? v) => v is List ? [for (final s in v) if (s is String && s.isNotEmpty) s] : const [];

/// Answer files come back as storage paths; the website shows them from the CDN the same way.
// shortcut: CDN host as hard-coded as on the website; read it from the server if it ever changes.
String answerFileUrl(String path) =>
    path.startsWith('http') ? path : 'https://cdn.edveo.co/${path.replaceFirst(RegExp('^/'), '')}';

bool isPdf(String url) => Uri.tryParse(url)?.path.toLowerCase().endsWith('.pdf') ?? false;

/// Half marks for a point, as backend AiAnswerMarking::partlyMarks: half, rounded down to the half.
double partlyMarks(double marks) => marks.floorToDouble() / 2;

/// One point of a question's answer checklist.
class MarkingPoint {
  MarkingPoint.fromJson(Map<String, dynamic> j)
      : description = J.str(j['description']),
        marks = _num(j['marks']),
        alternatives = _strings(j['alternatives']),
        wrongAnswers = _strings(j['wrong_answers']);

  final String description;
  final double marks;
  final List<String> alternatives;
  final List<String> wrongAnswers;
}

/// What the AI suggested for an answer (institutes with AI-first marking); the teacher confirms.
class AiSuggestion {
  AiSuggestion.fromJson(Map<String, dynamic> j)
      : status = J.str(j['status']),
        total = _numOrNull(j['total']),
        pointMarks = [for (final p in J.list(j['points'])) _num(p['marks'])],
        evidence = [for (final p in J.list(j['points'])) J.strOrNull(p['evidence'])],
        flags = _strings(j['flags']),
        transcript = J.strOrNull(j['transcript']);

  final String status;
  final double? total;
  final List<double> pointMarks;
  final List<String?> evidence;
  final List<String> flags;

  /// What the AI read from photographed answers (unclear words as [?]).
  final String? transcript;

  bool get queued => status == 'queued';

  /// A suggestion the teacher can start from.
  bool get usable => total != null && (status == 'ready' || status == 'needs_teacher');
}

const aiFlagText = {
  'runs_disagree': 'The AI gave different answers when it checked twice.',
  'evidence_not_found': 'The AI quoted words that are not in the answer.',
  'instruction_in_answer': 'The answer contains instructions to the marker.',
  'unclear_reading': 'The AI could not read every word in the photos. Check what it read against them.',
  'blank': 'The answer is blank.',
};

/// One written answer waiting for marks.
class MarkItem {
  MarkItem.fromJson(Map<String, dynamic> j)
      : responseId = J.integer(j['response_id']),
        resultId = J.integer(j['result_id']),
        questionId = J.integer(j['question_id']),
        studentId = J.integer(j['student_id']),
        studentName = J.str(j['student_name']),
        answer = J.strOrNull(j['student_answer']),
        photos = _strings(j['answer_images']).map(answerFileUrl).toList(),
        sheet = _strings(j['answer_sheet']).map(answerFileUrl).toList(),
        question = J.str(j['question_title']),
        questionImage = J.strOrNull(j['question_image_url']),
        questionFigure = J.strOrNull(j['question_figure_svg']),
        maxMarks = _num(j['question_max_marks']),
        checklist = J.list(j['marking_points']).map(MarkingPoint.fromJson).toList(),
        ai = j['ai_evaluation'] is Map ? AiSuggestion.fromJson(J.map(j['ai_evaluation'])) : null,
        marksAwarded = _numOrNull(j['marks_awarded']),
        feedback = J.strOrNull(j['grading_feedback']);

  final int responseId;
  final int resultId;
  final int questionId;
  final int studentId;
  final String studentName;
  final String? answer;
  final List<String> photos;

  /// The whole answer sheet of this attempt, when the exam takes one (same on every answer).
  final List<String> sheet;
  final String question;
  final String? questionImage;
  final String? questionFigure;
  final double maxMarks;
  final List<MarkingPoint> checklist;
  final AiSuggestion? ai;

  /// Set on an answer already marked (re-marking); null in the queue.
  final double? marksAwarded;
  final String? feedback;
}

/// Path or URL of each `{path, url}` file the result detail lists.
List<String> _files(Object? v) => [
      for (final f in J.list(v))
        if (J.str(f['url'], J.str(f['path'])).isNotEmpty) answerFileUrl(J.str(f['url'], J.str(f['path']))),
    ];

/// A marked written answer from GET quizzes/{id}/results/{resultId}, in the queue's shape so the
/// same answer card shows it. Only written answers with marks and an answer id can be re-marked.
List<MarkItem> markedWrittenAnswers(Map<String, dynamic> result, String student) => [
      for (final r in J.list(result['responses']))
        if (J.str(J.map(r['question'])['type']) == 'descriptive' &&
            r['marks_awarded'] != null &&
            J.intOrNull(r['response_id']) != null)
          MarkItem.fromJson({
            'response_id': r['response_id'],
            'result_id': result['id'],
            'question_id': r['question_id'],
            'student_id': result['user_id'],
            'student_name': student,
            'student_answer': r['answer_data'] is String ? r['answer_data'] : null,
            'answer_images': _files(r['answer_images']),
            'answer_sheet': _files(result['answer_sheet']),
            'question_title': J.map(r['question'])['title'],
            'question_image_url': J.strOrNull(J.map(r['question'])['image_url']),
            'question_figure_svg': J.strOrNull(J.map(r['question'])['figure_svg']),
            'question_max_marks': J.map(r['question'])['grade'],
            'marks_awarded': r['marks_awarded'],
            'grading_feedback': r['evaluator_feedback'],
          }),
    ];

/// One finished attempt on a quiz's results list.
class MarkedPaper {
  MarkedPaper.fromJson(Map<String, dynamic> j)
      : resultId = J.integer(j['id']),
        status = J.str(j['status']),
        score = _numOrNull(j['user_grade']),
        student = [J.str(J.map(j['user'])['first_name']), J.str(J.map(j['user'])['last_name'])]
            .where((s) => s.isNotEmpty)
            .join(' '),
        started = DateTime.tryParse(J.str(j['started_at']))?.toLocal(),
        submitted = DateTime.tryParse(J.str(j['submitted_at']))?.toLocal();

  final int resultId;

  /// passed · failed · partially_graded (written answers awaiting marks) · waiting (in progress)
  final String status;
  final double? score;
  final String student;
  final DateTime? started;
  final DateTime? submitted;

  /// Fully marked; only these take a re-mark (the server refuses the rest).
  bool get marked => status == 'passed' || status == 'failed';

  /// The website's labels for the status.
  String get statusLabel => switch (status) {
        'passed' => 'Passed',
        'failed' => 'Failed',
        'partially_graded' => 'Awaiting marks',
        'waiting' => 'In progress',
        _ => status,
      };

  /// Whole minutes from start to hand-in; null while in progress or when a time is missing.
  int? get minutes {
    if (started == null || submitted == null) return null;
    final d = submitted!.difference(started!);
    return d.isNegative ? null : (d.inSeconds / 60).round();
  }
}

/// The Results filters, as on the website: null = all.
const resultFilters = <String?, String>{
  null: 'All',
  'partially_graded': 'Awaiting marks',
  'passed': 'Passed',
  'failed': 'Failed',
  'waiting': 'In progress',
};

/// One page (50) of a quiz's results and whether more follow: highest marks first, else newest.
Future<({List<MarkedPaper> papers, bool more})> resultsPage(Dio dio, int quizId, int page,
    {String? status, bool byMarks = false}) async {
  final body = J.map((await dio.get<Object?>('/api/tenant/quizzes/$quizId/results', queryParameters: {
    'page': page,
    'per_page': 50,
    if (status != null) 'status': status,
    'sort_by': byMarks ? 'user_grade' : 'submitted_at',
    'sort_dir': 'desc',
  }))
      .data);
  final meta = J.map(body['meta']);
  return (
    papers: J.list(body['data']).map(MarkedPaper.fromJson).toList(),
    more: J.integer(meta['current_page']) < J.integer(meta['last_page']),
  );
}

final markedPaperProvider =
    FutureProvider.autoDispose.family<List<MarkItem>, ({int quizId, int resultId, String student})>((ref, k) async {
  final body = (await ref.read(studentDioProvider).get<Object?>('/api/tenant/quizzes/${k.quizId}/results/${k.resultId}')).data;
  return markedWrittenAnswers(J.map(J.map(body)['data']), k.student);
});

/// Changes marks on an answer already marked; only the teacher who marked it may (server rule).
Future<void> remarkAnswer(Dio dio, int quizId, int responseId, double marks, String feedback) => dio.post<Object?>(
      '/api/tenant/quizzes/$quizId/remark/$responseId',
      data: {'marks_awarded': marks, 'feedback': feedback.trim().isEmpty ? null : feedback.trim()},
    );

/// The queue's answers grouped by question (for marking one question across every paper), in order.
List<List<MarkItem>> byQuestion(List<MarkPaper> papers) {
  final groups = <int, List<MarkItem>>{};
  for (final p in papers) {
    for (final i in p.items) {
      groups.putIfAbsent(i.questionId, () => []).add(i);
    }
  }
  return groups.values.toList();
}

// ── Answer sheet pages the teacher files, and the paper as a PDF ────────────

/// Website limit (SubjectiveAnswerController).
const maxSheetPages = 20;

/// Files a page (photo or PDF the student sent) on a student's answer sheet; its storage path.
Future<String> uploadSheetPage(Dio dio, int quizId, int resultId, String file, String name) async => J.str(J.map((await dio
            .post<Object?>('/api/tenant/quizzes/$quizId/results/$resultId/answer-sheet',
                data: FormData.fromMap({'file': await MultipartFile.fromFile(file, filename: name)})))
        .data)['path']);

/// Removes a page (0-based) from a student's answer sheet.
Future<void> deleteSheetPage(Dio dio, int quizId, int resultId, int index) =>
    dio.delete<Object?>('/api/tenant/quizzes/$quizId/results/$resultId/answer-sheet/$index');

/// One student's written answers as a PDF, saved to [path].
Future<void> downloadAnswersPdf(Dio dio, int quizId, int resultId, String path) =>
    dio.download('/api/tenant/quizzes/$quizId/results/$resultId/written-answers.pdf', path);

/// One student's handed-in paper: every answer of it still to mark, in queue order.
class MarkPaper {
  MarkPaper(this.resultId, this.items);

  final int resultId;
  final List<MarkItem> items;

  String get student => items.first.studentName.isEmpty ? 'Student ${items.first.studentId}' : items.first.studentName;
  List<String> get sheet => items.first.sheet;
}

/// The queue's rows (one per unmarked answer) grouped into papers, in queue order.
List<MarkPaper> papersOf(List<MarkItem> items) {
  final byResult = <int, List<MarkItem>>{};
  for (final i in items) {
    byResult.putIfAbsent(i.resultId, () => []).add(i);
  }
  return [for (final e in byResult.entries) MarkPaper(e.key, e.value)];
}

final markingQueueProvider = FutureProvider.autoDispose.family<List<MarkPaper>, int>((ref, quizId) async {
  final body = (await ref.read(studentDioProvider).get<Object?>('/api/tenant/quizzes/$quizId/grading-queue')).data;
  return papersOf(J.list(J.map(body)['data']).map(MarkItem.fromJson).toList());
});

/// Sends the quiz's typed answers that have a checklist to the AI (`module.erp.answer_audit`);
/// the number of papers sent. Suggestions arrive in the queue as they finish.
Future<int> runAiMarking(Dio dio, int quizId) async => J.integer(
    J.map(J.map((await dio.post<Object?>('/api/tenant/quizzes/$quizId/ai-marking')).data)['data'])['papers']);

/// One quiz on the all-quizzes marking list.
class QuizToMark {
  QuizToMark.fromJson(Map<String, dynamic> j)
      : quizId = J.integer(j['quiz_id']),
        title = J.str(j['title'], 'Quiz'),
        papers = J.integer(j['papers']),
        answers = J.integer(j['answers']),
        aiQueued = J.integer(j['ai_queued']),
        oldest = DateTime.tryParse(J.str(j['oldest_submitted_at']))?.toLocal();

  final int quizId;
  final String title;
  final int papers;
  final int answers;
  final int aiQueued;

  /// When the longest-waiting paper was handed in.
  final DateTime? oldest;
}

/// Every quiz with answers still to mark, oldest hand-in first (GET /quizzes/grading-summary).
final markingSummaryProvider = FutureProvider.autoDispose<List<QuizToMark>>((ref) async {
  final body = (await ref.read(studentDioProvider).get<Object?>('/api/tenant/quizzes/grading-summary')).data;
  return J.list(J.map(body)['data']).map(QuizToMark.fromJson).toList();
});

Future<void> saveMarks(Dio dio, int quizId, int responseId, double marks, String feedback) => dio.post<Object?>(
      '/api/tenant/quizzes/$quizId/grade/$responseId',
      data: {'marks_awarded': marks, 'feedback': feedback.trim().isEmpty ? null : feedback.trim()},
    );
