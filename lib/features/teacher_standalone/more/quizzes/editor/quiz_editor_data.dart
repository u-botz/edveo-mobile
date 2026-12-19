import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Creating and editing a quiz on the website's routes (/api/tenant/quizzes…): quiz.create to
// create, quiz.edit for settings and questions. The quiz PUT replaces every field, so an edit
// sends back the whole quiz as loaded with only the app's fields changed.

const _base = '/api/tenant/quizzes';

double? _numOrNull(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';

/// Quiz types by the module that unlocks each (the server checks the same).
const quizTypes = {
  'practice_quiz': ('Practice quiz', 'feature.quiz.type.practice_quiz'),
  'mock_test': ('Mock test', 'feature.quiz.type.mock_test'),
  'pyq': ('Previous year paper', 'feature.quiz.type.pyq'),
  'subjective': ('Written exam', 'feature.quiz.type.subjective'),
};

/// The settings the app edits; everything else on the quiz is kept as it is.
class QuizForm {
  QuizForm({
    this.title = '',
    this.description = '',
    this.type = 'practice_quiz',
    this.minutes = 30,
    this.passPercent,
    this.negative,
    this.maxAttempts,
    this.cbt = false,
    this.shuffle = false,
    this.answerSheet = false,
    this.uploadMinutes = 10,
  });

  factory QuizForm.fromQuiz(Map<String, dynamic> q) => QuizForm(
        title: J.str(q['title']),
        description: J.str(q['description']),
        type: J.str(q['quiz_type'], 'practice_quiz'),
        minutes: J.integer(q['time_minutes']),
        passPercent: _numOrNull(q['pass_mark_percent']),
        negative: _numOrNull(q['negative_marking']),
        maxAttempts: J.intOrNull(q['max_attempts']),
        cbt: J.boolean(q['enable_cbt_mode']),
        shuffle: J.boolean(q['display_questions_randomly']),
        answerSheet: J.str(q['answer_mode']) == 'answer_sheet',
        uploadMinutes: J.integer(q['upload_minutes']),
      );

  String title;
  String description;
  String type;
  int minutes;
  double? passPercent;
  double? negative;
  int? maxAttempts;
  bool cbt;
  bool shuffle;
  bool answerSheet;
  int uploadMinutes;

  bool get written => type == 'subjective';
  bool get mockOrPyq => type == 'mock_test' || type == 'pyq';

  /// The app's fields, as both create and update take them.
  Map<String, Object?> fields() => {
        'title': title.trim(),
        'description': description.trim().isEmpty ? null : description.trim(),
        'time_minutes': minutes,
        'pass_mark_percent': passPercent,
        // Negative marking is for mock tests and previous-year papers (as the website sets it).
        'negative_marking': mockOrPyq ? negative : null,
        'max_attempts': maxAttempts,
        'enable_cbt_mode': cbt,
        'display_questions_randomly': shuffle,
        if (written) 'answer_mode': answerSheet ? 'answer_sheet' : 'per_question',
        if (written) 'upload_minutes': answerSheet ? uploadMinutes.clamp(0, 180) : 0,
      };

  /// POST body for a new quiz: the website's quick-create defaults plus the app's fields.
  Map<String, Object?> createBody() => {
        'quiz_type': type,
        'access_level': 'standalone',
        'is_free': true,
        'pass_mark': '0',
        ...fields(),
      };
}

/// The keys the quiz PUT accepts besides the app's own, sent back unchanged.
const _keptOnUpdate = [
  'access_level', 'is_free', 'course_id', 'exam_id', 'subject_id', 'chapter_id', 'topic_id', 'lesson_id',
  'lesson_type', 'pass_mark', 'default_mcq_grade', 'expiry_days', 'enable_mark_for_review',
  'enable_question_palette', 'show_section_summary', 'display_limited_questions', 'display_number_of_questions',
  'certificate',
];

/// PUT body: the loaded quiz's other fields as they were, the app's fields as edited.
Map<String, Object?> quizUpdateBody(Map<String, dynamic> quiz, QuizForm form) {
  // Schedules come back as {utc, local}; the PUT takes local time as Y-m-d\TH:i.
  String? schedule(Object? v) {
    final local = J.str(J.map(v)['local']);
    return local.length >= 16 ? local.substring(0, 16) : null;
  }

  return {
    for (final k in _keptOnUpdate) k: quiz[k],
    'access_starts_at': schedule(quiz['access_starts_at']),
    'access_ends_at': schedule(quiz['access_ends_at']),
    ...form.fields(),
  };
}

// ── Questions ───────────────────────────────────────────────────────────────

class EditOption {
  EditOption({this.id, this.title = '', this.correct = false, this.imageUrl});
  final int? id;
  String title;
  bool correct;
  String? imageUrl;
}

/// One match-the-following row; each side has text and may have a picture.
class EditPair {
  EditPair({this.left = '', this.right = '', this.leftImageUrl, this.rightImageUrl});
  String left;
  String right;
  String? leftImageUrl;
  String? rightImageUrl;
}

/// Every question type, as the website offers them.
const typeLabels = {
  'multiple': 'Multiple choice',
  'numerical': 'Number answer',
  'fill_in_blank': 'Fill in the blank',
  'match_following': 'Match the following',
  'descriptive': 'Written answer',
};

class EditQuestion {
  EditQuestion({
    this.id,
    this.type = 'multiple',
    this.title = '',
    this.marks = 1,
    this.explanation = '',
    List<EditOption>? options,
    this.answer,
    List<EditPair>? pairs,
    this.imageUrl,
    this.raw = const {},
  })  : options = options ?? [EditOption(), EditOption(), EditOption(), EditOption()],
        pairs = pairs ?? [EditPair(), EditPair()];

  factory EditQuestion.fromJson(Map<String, dynamic> j) => EditQuestion(
        id: J.intOrNull(j['id']),
        type: J.str(j['type'], 'multiple'),
        title: J.str(j['title']),
        marks: _numOrNull(j['grade']) ?? 1,
        explanation: J.str(j['correct_explanation']),
        options: [
          for (final o in J.list(j['options']))
            EditOption(
              id: J.intOrNull(o['id']),
              title: J.str(o['title']),
              correct: J.boolean(o['is_correct']),
              imageUrl: J.strOrNull(o['image_url']),
            ),
        ],
        answer: _numOrNull(j['correct_numerical_value']),
        pairs: [
          for (final p in [...J.list(j['pairs'])]
            ..sort((a, b) => J.integer(J.map(a)['sort_order']).compareTo(J.integer(J.map(b)['sort_order']))))
            EditPair(
              left: J.str(p['left_text']),
              right: J.str(p['right_text']),
              leftImageUrl: J.strOrNull(p['left_image_url']),
              rightImageUrl: J.strOrNull(p['right_image_url']),
            ),
        ],
        imageUrl: J.strOrNull(j['image_url']),
        raw: j,
      );

  final int? id;
  String type;
  String title;
  double marks;
  String explanation;
  List<EditOption> options;
  double? answer;
  List<EditPair> pairs;

  /// The picture shown with the question.
  String? imageUrl;

  /// The question as loaded: what the app doesn't edit (video, solution picture, checklist, section, bank links).
  final Map<String, dynamic> raw;

  bool get editable => typeLabels.containsKey(type);

  /// Switches type. Options are kept between multiple choice and fill in the blank only when
  /// they still mean the same thing, so wrong options never become accepted answers.
  void setType(String next) {
    if (next == type) return;
    if (next == 'fill_in_blank') {
      options = [EditOption(correct: true)];
    } else if (next == 'multiple' && type == 'fill_in_blank') {
      options = [EditOption(), EditOption(), EditOption(), EditOption()];
    }
    while (next == 'multiple' && options.length < 4) {
      options.add(EditOption());
    }
    if (next == 'match_following' && pairs.length < 2) pairs = [...pairs, for (var i = pairs.length; i < 2; i++) EditPair()];
    type = next;
  }

  // The server (and the website) need text on every option; a picture goes beside it.
  List<EditOption> get _filled => [for (final o in options) if (o.title.trim().isNotEmpty) o];

  /// Why it can't be saved yet, or null.
  String? problem() {
    if (title.replaceAll(RegExp('<[^>]+>'), '').trim().isEmpty) return 'Write the question.';
    if (marks <= 0) return 'Marks must be more than 0.';
    if (type == 'multiple') {
      final bare = options.indexWhere((o) => o.imageUrl != null && o.title.trim().isEmpty);
      if (bare >= 0) return 'Option ${String.fromCharCode(65 + bare)} has a picture: add a word or two of text too.';
      final filled = _filled;
      if (filled.length < 2) return 'Add at least two options.';
      if (!filled.any((o) => o.correct)) return 'Tick the right answer.';
    }
    if (type == 'fill_in_blank' && _filled.isEmpty) return 'Add the right answer.';
    if (type == 'match_following') {
      if (pairs.length < 2) return 'Add at least two pairs.';
      if (pairs.any((p) => p.left.trim().isEmpty || p.right.trim().isEmpty)) return 'Fill both sides of every pair.';
    }
    if (type == 'numerical' && answer == null) return 'Enter the right number.';
    return null;
  }

  /// POST/PUT body: the loaded question's other fields kept, the app's fields as edited.
  Map<String, Object?> body({String? sectionKey}) {
    final filled = _filled;
    return {
      for (final k in const [
        'video_url', 'solution_image_url', 'solution_video_url', 'figure_svg', 'section_key',
        'difficulty_level', 'bank_exam_id', 'bank_subject_id', 'bank_chapter_id', 'bank_topic_id',
      ])
        if (raw[k] != null) k: raw[k],
      if (id == null && sectionKey != null) 'section_key': sectionKey,
      'title': title.trim(),
      'image_url': imageUrl,
      'type': type,
      'grade': _n(marks),
      'correct_explanation': explanation.trim().isEmpty ? null : explanation.trim(),
      'options': type == 'multiple' || type == 'fill_in_blank'
          ? [
              for (final (i, o) in filled.indexed)
                {
                  if (o.id != null) 'id': o.id,
                  'title': o.title.trim(),
                  // Every fill-in option is an accepted answer, as the website saves them.
                  'is_correct': type == 'fill_in_blank' || o.correct,
                  'image_url': type == 'multiple' ? o.imageUrl : null,
                  'sort_order': i + 1,
                },
            ]
          : const [],
      'pairs': type == 'match_following'
          ? [
              for (final (i, p) in pairs.indexed)
                {
                  'left_text': p.left.trim(),
                  'right_text': p.right.trim(),
                  'left_image_url': p.leftImageUrl,
                  'right_image_url': p.rightImageUrl,
                  'is_correct': true,
                  'sort_order': i + 1,
                },
            ]
          : const [],
      'correct_numerical_value': type == 'numerical' ? answer : null,
      // A written answer keeps its checklist; others have none.
      'marking_points': type == 'descriptive' ? (raw['marking_points'] ?? const []) : const [],
    };
  }
}

/// One quiz as the editor needs it: the raw quiz (for the PUT), its questions and section keys.
class EditableQuiz {
  EditableQuiz(this.raw)
      : questions = [for (final q in J.list(raw['questions'])) EditQuestion.fromJson(q)]
          ..sort((a, b) => J.integer(a.raw['sort_order']).compareTo(J.integer(b.raw['sort_order']))),
        sections = [for (final s in J.list(raw['sections'])) (key: J.str(s['key']), title: J.str(s['title']))];

  final Map<String, dynamic> raw;
  final List<EditQuestion> questions;
  final List<({String key, String title})> sections;

  int get id => J.integer(raw['id']);
  String get title => J.str(raw['title'], 'Quiz');
  String get status => J.str(raw['status']);
  double get totalMarks => questions.fold<double>(0, (s, q) => s + q.marks);
}

final editableQuizProvider = FutureProvider.autoDispose.family<EditableQuiz, int>((ref, id) async {
  final body = (await ref.read(studentDioProvider).get<Object?>('$_base/$id')).data;
  return EditableQuiz(J.map(J.map(body)['data']));
});

class QuizEditorApi {
  QuizEditorApi(this._dio);
  final Dio _dio;

  /// The new quiz's id. A mock test or previous-year paper gets the website's default section
  /// (it can't be published without one); if that fails the quiz is still made.
  Future<({int id, bool sectionFailed})> create(QuizForm form) async {
    final r = await _dio.post<Object?>(_base, data: form.createBody());
    final id = J.integer(J.map(J.map(r.data)['data'])['id']);
    var sectionFailed = false;
    if (form.mockOrPyq) {
      try {
        await _dio.post<Object?>('$_base/$id/sections', data: {
          'title': 'Default section',
          'key': 'default_section',
          'sort_order': 1,
          if (form.minutes > 0) 'time_minutes': form.minutes,
        });
      } on DioException {
        sectionFailed = true;
      }
    }
    return (id: id, sectionFailed: sectionFailed);
  }

  Future<void> update(EditableQuiz quiz, QuizForm form) =>
      _dio.put<Object?>('$_base/${quiz.id}', data: quizUpdateBody(quiz.raw, form));

  Future<void> saveQuestion(int quizId, EditQuestion q, {String? sectionKey, int? sortOrder}) => q.id == null
      ? _dio.post<Object?>('$_base/$quizId/questions',
          data: {...q.body(sectionKey: sectionKey), if (sortOrder != null) 'sort_order': sortOrder})
      : _dio.put<Object?>('$_base/$quizId/questions/${q.id}', data: q.body());

  /// Files a question picture under the quiz (JPG/PNG/WebP/HEIC, ≤ 10 MB) and returns its URL.
  Future<String> uploadImage(int quizId, String path, String name) async => J.str(J.map(J.map((await _dio.post<Object?>(
              '$_base/$quizId/question-images',
              data: FormData.fromMap({'image': await MultipartFile.fromFile(path, filename: name)})))
          .data)['data'])['url']);

  Future<void> deleteQuestion(int quizId, int questionId) => _dio.delete<Object?>('$_base/$quizId/questions/$questionId');

  Future<void> reorder(int quizId, List<EditQuestion> ordered) => _dio.post<Object?>(
        '$_base/$quizId/questions/reorder',
        data: {
          'question_order_map': [
            for (final (i, q) in ordered.indexed) {'question_id': q.id, 'sort_order': i + 1},
          ],
        },
      );
}

final quizEditorApiProvider = Provider<QuizEditorApi>((ref) => QuizEditorApi(ref.read(studentDioProvider)));
