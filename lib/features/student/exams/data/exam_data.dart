import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Ported from edufill-app/lib/features/tests/exams_data.dart, objective exams only.
//
// The website's student exam API. Not /api/mobile/student/quizzes: that one sends the right
// answers with the questions (it was made for practice feedback), which would let a student
// read them off a graded exam. This one keeps answers on the server until the result.
const _base = '/api/tenant/student/quizzes';

/// Server time minus phone time, so a countdown runs on the institute's clock, not a phone set wrong.
class ExamClock {
  const ExamClock([this.offset = Duration.zero]);

  factory ExamClock.from(Object? body) {
    final server = DateTime.tryParse(J.str(J.map(body)['server_now']));
    return ExamClock(server == null ? Duration.zero : server.difference(DateTime.now()));
  }

  final Duration offset;
  DateTime now() => DateTime.now().add(offset);
}

/// "02:14:05" under a day, "1d 2h 14m" beyond it — the website's format.
String countdown(Duration left) {
  final total = (left.inMilliseconds / 1000).ceil().clamp(0, 1 << 31);
  final d = total ~/ 86400, h = total % 86400 ~/ 3600, m = total % 3600 ~/ 60, s = total % 60;
  String p(int n) => n.toString().padLeft(2, '0');
  return d > 0 ? '${d}d ${h}h ${m}m' : '${p(h)}:${p(m)}:${p(s)}';
}

double _num(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? fallback;
double? _numOrNull(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));

/// `{utc, local}` from the timezone-aware formatter, or a plain timestamp.
DateTime? _when(Object? v) => DateTime.tryParse(J.str(v is Map ? v['utc'] : v));

class Exam {
  Exam.fromJson(Map<String, dynamic> j)
      : id = J.integer(j['id']),
        title = J.str(j['title'], 'Exam'),
        description = J.strOrNull(j['description']),
        // No default: an exam with no type is not a mock test (the web shows it without CBT).
        type = J.str(j['quiz_type']),
        minutes = J.intOrNull(j['time_minutes']),
        totalMarks = _num(j['total_mark']),
        passMark = _numOrNull(j['pass_mark']),
        passMarkPercent = _numOrNull(j['pass_mark_percent']),
        maxAttempts = J.intOrNull(j['max_attempts']),
        questionCount = J.integer(j['questions_count']),
        courseTitle = J.strOrNull(j['course_title']),
        opensAt = _when(j['access_starts_at']),
        closesAt = _when(j['access_ends_at']),
        manualOpen = J.boolean(j['admin_controlled_access']),
        answerSheet = J.str(j['answer_mode']) == 'answer_sheet',
        uploadMinutes = J.integer(j['upload_minutes']),
        cbtMode = J.boolean(j['enable_cbt_mode']),
        showSectionSummary = J.boolean(j['show_section_summary']),
        negativeMarking = _numOrNull(j['negative_marking']),
        paper = [
          for (final p in J.list(j['question_paper']))
            if (J.strOrNull(p['url']) != null) (name: J.str(p['name'], 'Question paper'), url: J.str(p['url'])),
        ];

  final int id;
  final String title;
  final String? description;

  /// practice_quiz · mock_test · pyq · subjective
  final String type;
  final int? minutes;
  final double totalMarks;
  final double? passMark;
  final double? passMarkPercent;
  final int? maxAttempts;
  final int questionCount;
  final String? courseTitle;
  final DateTime? opensAt;
  final DateTime? closesAt;

  /// Opened and closed by the teacher by hand, so the schedule does not apply.
  final bool manualOpen;
  /// Written exam answered on paper and uploaded as pages, not question by question.
  final bool answerSheet;

  /// Answer-sheet exams: minutes to upload the pages after the writing time ends.
  final int uploadMinutes;

  /// The institute switched the NTA-style screen on for this exam (Settings → CBT mode).
  final bool cbtMode;

  /// CBT screen: the per-section answered / marked / not-answered counts in the palette.
  final bool showSectionSummary;

  /// The NTA computer-based-test screen, as the web picks it: mock tests and previous-year papers
  /// always, any other objective exam when the institute turned CBT mode on.
  bool get practice => type == 'practice_quiz';

  bool get cbt => type != 'subjective' && (type == 'mock_test' || type == 'pyq' || cbtMode);
  final double? negativeMarking;

  /// A question paper uploaded as files (PDF or photos) instead of typed questions.
  final List<({String name, String url})> paper;

  double? get passMarks => passMarkPercent != null && totalMarks > 0 ? totalMarks * passMarkPercent! / 100 : passMark;

  bool upcoming(ExamClock c) => !manualOpen && opensAt != null && opensAt!.isAfter(c.now());
  bool closed(ExamClock c) => closesAt != null && closesAt!.isBefore(c.now());
}

class ExamOption {
  const ExamOption(this.id, this.text, this.imageUrl);
  final int id;
  final String text;
  final String? imageUrl;
}

class ExamPair {
  const ExamPair(this.id, this.left, this.right);
  final int id;
  final String left;
  final String? right;
}

class ExamQuestion {
  factory ExamQuestion.fromJson(Map<String, dynamic> j) {
    final v = J.map(j['question_version']);
    final section = J.map(v['section']);
    final pairs = [...J.list(v['pairs'])]
      ..sort((a, b) => J.integer(a['sort_order']).compareTo(J.integer(b['sort_order'])));
    return ExamQuestion._(
      id: J.integer(j['question_id']),
      directions: J.strOrNull(v['directions'])?.trim(),
      orOf: J.intOrNull(v['or_of']),
      figureSvg: J.strOrNull(v['figure_svg']),
      text: J.str(v['title']),
      type: J.str(v['type'], 'multiple'),
      marks: _num(v['grade'], 1),
      imageUrl: J.strOrNull(v['image_url']),
      section: J.strOrNull(section['title']),
      sectionId: J.intOrNull(section['id']),
      sectionMinutes: J.integer(section['resolved_time_minutes']),
      sectionNegative: _numOrNull(section['resolved_negative_marking']),
      sectionNote: J.strOrNull(section['instructions']),
      options: J
          .list(v['options'])
          .map((o) => ExamOption(J.integer(o['id']), J.str(o['title']), J.strOrNull(o['image_url'])))
          .toList(),
      pairs: pairs
          .map((p) => ExamPair(J.integer(p['id']), J.str(p['left_text']), J.strOrNull(p['right_text'])))
          .toList(),
    );
  }

  const ExamQuestion._({
    required this.id,
    this.directions,
    this.orOf,
    this.figureSvg,
    required this.text,
    required this.type,
    required this.marks,
    this.imageUrl,
    this.section,
    this.sectionId,
    this.sectionMinutes = 0,
    this.sectionNegative,
    this.sectionNote,
    required this.options,
    required this.pairs,
  });

  /// The question id answers are keyed by (not the snapshot id).
  final int id;

  /// Printed before a group of questions that share it (e.g. Assertion–Reason).
  final String? directions;

  /// Internal choice: the id of the question this one is the OR of (the pair's first question).
  final int? orOf;

  /// A code-drawn figure (SVG markup), shown under the question text.
  final String? figureSvg;
  final String text;

  /// mcq_single · multiple · mcq_multiple · true_false · numerical · fill_in_blank · match_following · descriptive
  final String type;
  final double marks;
  final String? imageUrl;
  final String? section;
  final int? sectionId;

  /// The section's own time (shown, not enforced) and negative marking, when it has them.
  final int sectionMinutes;
  final double? sectionNegative;

  /// A passage the section's questions refer to.
  final String? sectionNote;
  final List<ExamOption> options;
  final List<ExamPair> pairs;

  bool get written => type == 'descriptive';
  bool get multiSelect => type == 'mcq_multiple';
  bool get match => type == 'match_following' || type == 'match_the_following';
  bool get trueFalse => type == 'true_false';
  bool get numeric => type == 'numerical';
  bool get blank => type == 'fill_in_blank' || type == 'fill_in_the_blank';
}

/// Whether [value] (in the website's answer format) counts as answered.
/// Formats: option id · `{optionId: true}` (multi) · bool (true/false) · text · `{pairId: rightText}` (match).
bool isAnswered(Object? value) => switch (value) {
      null => false,
      String s => s.trim().isNotEmpty,
      Map m => m.values.any((v) => v == true || (v is String && v.isNotEmpty)),
      _ => true,
    };

/// An uploaded file: the storage path the server keeps, and a signed URL to show it.
typedef Upload = ({String path, String url});

List<Upload> _uploads(Object? v) => J.list(v).map((p) => (path: J.str(p['path']), url: J.str(p['url']))).toList();

/// A written (descriptive) answer: typed text and/or photos of a handwritten answer.
class WrittenAnswer {
  WrittenAnswer({this.text = '', List<Upload>? images}) : images = images ?? [];
  String text;
  final List<Upload> images;
  bool get isEmpty => text.trim().isEmpty && images.isEmpty;
}

/// The OR-choice note for the question at [index], shown on both questions of the pair, numbered
/// as the student sees them; null for an ordinary question. Same wording as the website.
String? orChoiceNote(List<ExamQuestion> qs, int index) {
  final q = qs[index];
  final partner = q.orOf != null
      ? qs.indexWhere((o) => o.id == q.orOf)
      : qs.indexWhere((o) => o.orOf == q.id);
  if (partner < 0) return null;
  final (a, b) = partner < index ? (partner, index) : (index, partner);
  return 'OR choice: answer either Question ${a + 1} or Question ${b + 1}, not both. Only one of them is marked.';
}

class ExamAttempt {
  ExamAttempt.fromJson(Map<String, dynamic> d)
      : startedAt = DateTime.tryParse(J.str(J.map(d['result'])['started_at'])),
        questions = J.list(d['questions']).map(ExamQuestion.fromJson).toList(),
        sheet = _uploads(J.map(d['result'])['answer_sheet']),
        draft = {
          for (final e in J.map(J.map(d['result'])['draft_answers']).entries)
            if (int.tryParse(e.key) != null && e.value != null) int.parse(e.key): e.value as Object,
        },
        written = {
          for (final a in J.list(d['answers']))
            J.integer(a['question_id']):
                WrittenAnswer(text: J.str(a['text_response']), images: _uploads(a['answer_images'])),
        };

  final DateTime? startedAt;
  final List<ExamQuestion> questions;

  /// Answer-sheet pages already uploaded, in page order.
  final List<Upload> sheet;
  final Map<int, Object> draft;

  /// Written answers saved earlier, by question id.
  final Map<int, WrittenAnswer> written;
}

// ── Results ──────────────────────────────────────────────────────────────────

class ResultQuestion {
  ResultQuestion.fromJson(Map<String, dynamic> j)
      : title = J.str(j['title']),
        explanation = J.strOrNull(j['correct_explanation']),
        grade = _num(j['grade']),
        subject = J.strOrNull(j['subject']),
        chapter = J.strOrNull(j['chapter']),
        correctNumber = _numOrNull(j['correct_numerical_value']),
        options = J
            .list(j['options'])
            .map((o) => (id: J.integer(o['id']), text: J.str(o['title']), correct: J.boolean(o['is_correct'])))
            .toList(),
        pairs = J.list(j['pairs']).map((p) => (id: J.integer(p['id']), left: J.str(p['left_text']), right: J.str(p['right_text']))).toList();

  final String title;
  final String? explanation;

  /// Marks the question is worth, and where it sits (null on an older server).
  final double grade;
  final String? subject;
  final String? chapter;
  final double? correctNumber;
  final List<({int id, String text, bool correct})> options;
  final List<({int id, String left, String right})> pairs;

  /// The student's answer in words.
  String describe(Object? answer, String Function(String) plain) {
    String option(Object? id) => options.where((o) => '${o.id}' == '$id').map((o) => plain(o.text)).firstOrNull ?? '$id';
    return switch (answer) {
      null => '',
      bool b => b ? 'True' : 'False',
      int _ || double _ when options.isNotEmpty => option(answer),
      String s when options.isNotEmpty && int.tryParse(s) != null => option(s),
      Map m when pairs.isNotEmpty => [
          for (final p in pairs)
            if ('${m['${p.id}'] ?? ''}'.isNotEmpty) '${plain(p.left)} → ${plain('${m['${p.id}']}')}',
        ].join('\n'),
      Map m => m.entries.where((e) => e.value == true).map((e) => option(e.key)).join(', '),
      _ => '$answer',
    };
  }

  /// The right answer in words, when the question has one.
  String? correctAnswer(String Function(String) plain) {
    if (options.any((o) => o.correct)) {
      return options.where((o) => o.correct).map((o) => plain(o.text)).join(', ');
    }
    if (pairs.isNotEmpty) return pairs.map((p) => '${plain(p.left)} → ${plain(p.right)}').join('\n');
    final n = correctNumber;
    if (n != null) return n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
    return null;
  }
}

class ExamResponse {
  ExamResponse.fromJson(Map<String, dynamic> j, [Map<String, dynamic> times = const {}])
      : time = switch (J.intOrNull(times['${j['question_id']}'])) {
          final ms? => Duration(milliseconds: ms),
          null => null,
        },
        answered = J.boolean(j['answered']),
        answer = j['answer_data'],
        correct = j['is_correct'] is bool ? j['is_correct'] as bool : null,
        marks = _numOrNull(j['marks_awarded']),
        question = j['question'] is Map ? ResultQuestion.fromJson(J.map(j['question'])) : null;

  /// Time spent on the question; null when it wasn't recorded.
  final Duration? time;
  final bool answered;
  final Object? answer;
  final bool? correct;
  final double? marks;

  /// Absent until the attempt is fully marked.
  final ResultQuestion? question;
}

class ExamResult {
  ExamResult.fromJson(Map<String, dynamic> j)
      : userId = J.integer(j['user_id']),
        status = J.str(j['status']),
        score = _num(j['total_score']),
        passed = J.boolean(j['is_passed']),
        timeTaken = Duration(seconds: J.integer(j['time_taken_seconds'])),
        responses = J.list(j['responses']).map((r) => ExamResponse.fromJson(r, J.map(j['question_times']))).toList();

  /// Whose attempt: finds "You" on the leaderboard.
  final int userId;
  final String status;
  final double score;
  final bool passed;
  final Duration timeTaken;
  final List<ExamResponse> responses;

  bool get awaitingGrading => status == 'waiting' || status == 'partially_graded';
  int get correctCount => responses.where((r) => r.correct == true).length;
  int get wrongCount => responses.where((r) => r.correct == false).length;
  int get skippedCount => responses.where((r) => !r.answered).length;
}

/// One submitted attempt from `my-results`.
class ExamAttemptSummary {
  ExamAttemptSummary.fromJson(Map<String, dynamic> j)
      : resultId = J.integer(j['result_id']),
        quizId = J.integer(j['quiz_id']),
        title = J.str(j['quiz_title'], 'Exam'),
        type = J.str(j['quiz_type']),
        score = _numOrNull(j['score']),
        totalMark = _numOrNull(j['total_mark']),
        passed = J.boolean(j['is_passed']),
        status = J.str(j['status']),
        submittedAt = DateTime.tryParse(J.str(j['submitted_at']))?.toLocal();

  final int resultId;
  final int quizId;
  final String title;
  final String type;
  final double? score;
  final double? totalMark;
  final bool passed;
  final String status;
  final DateTime? submittedAt;

  /// Handed in, but the teacher has not finished marking the written answers.
  bool get awaitingGrading => status == 'waiting' || status == 'partially_graded';
  int? get percent => score != null && totalMark != null && totalMark! > 0 ? (score! / totalMark! * 100).round() : null;
}

class ExamHistoryPage {
  const ExamHistoryPage(this.items, this.page, this.lastPage);
  final List<ExamAttemptSummary> items;
  final int page;
  final int lastPage;
  bool get hasMore => page < lastPage;

  /// `my-results` page; pagination sits in `meta` or beside `data`.
  factory ExamHistoryPage.fromBody(Map<String, dynamic> raw, int page) {
    final meta = J.map(raw['meta']).isNotEmpty ? J.map(raw['meta']) : raw;
    return ExamHistoryPage(
      J.list(raw['data']).map(ExamAttemptSummary.fromJson).where((a) => a.submittedAt != null).toList(),
      J.intOrNull(meta['current_page']) ?? page,
      J.intOrNull(meta['last_page']) ?? page,
    );
  }
}

/// Every submitted attempt, newest first, 50 a page (the website's result history).
final examHistoryPageProvider = FutureProvider.autoDispose.family<ExamHistoryPage, int>((ref, page) async {
  final body = (await ref
          .read(studentDioProvider)
          .get<Object?>('$_base/my-results', queryParameters: {'per_page': 50, 'page': page}))
      .data;
  return ExamHistoryPage.fromBody(J.map(body), page);
});

/// One rank-list row. Others come back as "Anonymous Student"; only the caller's own name is sent.
typedef LeaderRow = ({int userId, String name, double score, Duration time});

/// Empty when the institute does not have the leaderboard module (the endpoint answers 403).
final leaderboardProvider = FutureProvider.autoDispose.family<List<LeaderRow>, int>((ref, quizId) async {
  try {
    final r = await ref.read(studentDioProvider).get<Object?>('$_base/$quizId/leaderboard');
    return J
        .list(_data(r))
        .map((x) => (
              userId: J.integer(x['user_id']),
              name: J.str(x['name'], 'Student'),
              score: _num(x['score']),
              time: Duration(seconds: J.integer(x['time_taken_seconds'])),
            ))
        .toList();
  } on DioException {
    return const [];
  }
});

// ── Calls ────────────────────────────────────────────────────────────────────

Object? _data(Response<Object?> r) => J.map(r.data)['data'];

/// The exam and the server's clock.
final examProvider = FutureProvider.autoDispose.family<(Exam, ExamClock), int>((ref, id) async {
  final body = (await ref.read(studentDioProvider).get<Object?>('$_base/$id')).data;
  return (Exam.fromJson(J.map(J.map(body)['data'])), ExamClock.from(body));
});

class ExamsApi {
  ExamsApi(this._dio);
  final Dio _dio;

  String _attempt(int quizId, int resultId) => '$_base/$quizId/attempt/$resultId';

  /// The attempt started earlier and not handed in, to carry on in it.
  Future<int?> openAttempt(int quizId) async {
    final d = _data(await _dio.get<Object?>('$_base/$quizId/open-attempt'));
    return d is Map ? J.intOrNull(d['id']) : null;
  }

  Future<int> start(int quizId) async =>
      J.integer(J.map(_data(await _dio.post<Object?>('$_base/$quizId/start')))['result_id']);

  /// A new attempt with only the questions answered wrong (practice quizzes, `feature.quiz.retry_wrong`).
  Future<int> retryWrong(int quizId, int resultId) async => J.integer(
      J.map(_data(await _dio.post<Object?>('$_base/$quizId/result/$resultId/retry-wrong')))['result_id']);

  Future<ExamAttempt> attempt(int quizId, int resultId) async =>
      ExamAttempt.fromJson(J.map(_data(await _dio.get<Object?>(_attempt(quizId, resultId)))));

  static Map<String, Object> _keyed(Map<int, Object> answers) => {for (final e in answers.entries) '${e.key}': e.value};

  Future<void> saveDraft(int quizId, int resultId, Map<int, Object> answers) =>
      _dio.put<Object?>('${_attempt(quizId, resultId)}/draft', data: {'answers': _keyed(answers)});

  Future<void> saveWritten(int quizId, int resultId, int questionId, WrittenAnswer a) =>
      _dio.put<Object?>('${_attempt(quizId, resultId)}/answers/$questionId', data: {
        'text_response': a.text.trim().isEmpty ? null : a.text,
        'answer_images': [for (final i in a.images) i.path],
      });

  Future<Upload> _upload(String path, String field, String file, String name) async {
    final d = J.map(_data(await _dio.post<Object?>(path,
        data: FormData.fromMap({field: await MultipartFile.fromFile(file, filename: name)}))));
    return (path: J.str(d['path']), url: J.str(d['url']));
  }

  Future<Upload> uploadAnswerPhoto(int quizId, int resultId, int questionId, String file, String name) =>
      _upload('${_attempt(quizId, resultId)}/answers/$questionId/images', 'image', file, name);

  Future<void> deleteAnswerPhoto(int quizId, int resultId, int questionId, int index) =>
      _dio.delete<Object?>('${_attempt(quizId, resultId)}/answers/$questionId/images/$index');

  Future<Upload> uploadSheetPage(int quizId, int resultId, String file, String name) =>
      _upload('${_attempt(quizId, resultId)}/answer-sheet', 'file', file, name);

  Future<void> deleteSheetPage(int quizId, int resultId, int index) =>
      _dio.delete<Object?>('${_attempt(quizId, resultId)}/answer-sheet/$index');

  Future<void> submit(int quizId, int resultId, Map<int, Object> answers, Set<int> flagged,
          [Map<int, int> times = const {}]) =>
      _dio.post<Object?>('${_attempt(quizId, resultId)}/submit', data: {
        'answers': _keyed(answers),
        if (times.isNotEmpty) 'question_times': {for (final e in times.entries) '${e.key}': e.value},
        if (flagged.isNotEmpty) 'flagged_question_ids': flagged.toList(),
      });

  Future<ExamResult> result(int quizId, int resultId) async =>
      ExamResult.fromJson(J.map(_data(await _dio.get<Object?>('$_base/$quizId/result/$resultId'))));
}

final examsApiProvider = Provider<ExamsApi>((ref) => ExamsApi(ref.read(studentDioProvider)));

final examResultProvider = FutureProvider.autoDispose.family<ExamResult, ({int quizId, int resultId})>(
  (ref, k) => ref.read(examsApiProvider).result(k.quizId, k.resultId),
);

/// The HTTP status of a failed call, or null when the request never got an answer (no internet).
int? statusOf(Object e) => e is DioException ? e.response?.statusCode : null;
