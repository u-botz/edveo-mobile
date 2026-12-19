import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../courses/data/course_detail_data.dart' show J, studentDioProvider;

// Ported from edufill-app/lib/features/practice. Chapter practice
// (`feature.quiz.chapter_practice`): unlimited questions from the academy's question bank, a
// chapter at a time, each checked straight away.
const _base = '/api/mobile/student/practice';

class PracticeProgress {
  const PracticeProgress({this.questions = 0, this.answered = 0, this.correct = 0, this.mistakes = 0});

  factory PracticeProgress.fromJson(Map<String, dynamic> j) => PracticeProgress(
    questions: J.integer(j['questions']),
    answered: J.integer(j['answered']),
    correct: J.integer(j['correct']),
    mistakes: J.integer(j['mistakes']),
  );

  /// Practice questions in the chapter.
  final int questions;

  /// Different questions answered at least once.
  final int answered;

  /// Of those, the ones whose last answer was right.
  final int correct;

  /// The ones whose last answer was wrong: what "Redo mistakes" serves.
  final int mistakes;

  /// 0–1 of the chapter tried.
  double get covered => questions == 0 ? 0 : (answered / questions).clamp(0, 1).toDouble();

  /// Right answers out of those tried, or null before the first.
  int? get accuracy => answered == 0 ? null : (correct * 100 / answered).round();
}

class PracticeTopic {
  const PracticeTopic({
    required this.id,
    required this.name,
    required this.questions,
    this.mastery,
    this.correctPct,
  });

  factory PracticeTopic.fromJson(Map<String, dynamic> t) {
    final m = t['mastery'];
    return PracticeTopic(
      id: J.integer(t['id']),
      name: J.str(t['name'], 'Topic'),
      questions: J.integer(t['questions']),
      mastery: m is Map ? J.str(m['level']) : null,
      correctPct: m is Map ? double.tryParse('${m['correct_pct']}') : null,
    );
  }

  final int id;
  final String name;
  final int questions;

  /// The student's own level here (weak, developing, proficient, mastered); null before any answers.
  final String? mastery;
  final double? correctPct;
}

/// A topic to work on, with the chapter it opens in.
typedef WeakTopic = ({PracticeChapter chapter, PracticeTopic topic, String subject});

/// Weak topics first, then developing ones; worst score first inside each.
List<WeakTopic> weakTopics(List<PracticeExam> exams) {
  const rank = {'weak': 0, 'developing': 1};
  final out = <WeakTopic>[
    for (final e in exams)
      for (final s in e.subjects)
        for (final c in s.chapters)
          for (final t in c.topics)
            if (rank.containsKey(t.mastery) && t.questions > 0) (chapter: c, topic: t, subject: s.name),
  ];
  out.sort((a, b) {
    final r = rank[a.topic.mastery]!.compareTo(rank[b.topic.mastery]!);
    return r != 0 ? r : (a.topic.correctPct ?? 0).compareTo(b.topic.correctPct ?? 0);
  });
  return out;
}

class PracticeChapter {
  const PracticeChapter({
    required this.id,
    required this.name,
    required this.progress,
    this.saved = 0,
    this.topics = const [],
  });

  factory PracticeChapter.fromJson(Map<String, dynamic> j) => PracticeChapter(
    id: J.integer(j['id']),
    name: J.str(j['name'], 'Chapter'),
    progress: PracticeProgress.fromJson(j),
    saved: J.integer(j['saved']),
    topics: J.list(j['topics']).map(PracticeTopic.fromJson).toList(),
  );

  final int id;
  final String name;
  final PracticeProgress progress;

  /// Questions the student saved to study later.
  final int saved;

  /// Topics with practice questions; empty when the academy hasn't tagged any.
  final List<PracticeTopic> topics;
}

class PracticeSubject {
  const PracticeSubject({required this.id, required this.name, required this.chapters});

  factory PracticeSubject.fromJson(Map<String, dynamic> j) => PracticeSubject(
    id: J.integer(j['id']),
    name: J.str(j['name'], 'Subject'),
    chapters: J.list(j['chapters']).map(PracticeChapter.fromJson).toList(),
  );

  final int id;
  final String name;
  final List<PracticeChapter> chapters;
}

class PracticeExam {
  const PracticeExam({required this.id, required this.name, required this.subjects});

  factory PracticeExam.fromJson(Map<String, dynamic> j) => PracticeExam(
    id: J.integer(j['id']),
    name: J.str(j['name'], 'Exam'),
    subjects: J.list(j['subjects']).map(PracticeSubject.fromJson).toList(),
  );

  final int id;
  final String name;
  final List<PracticeSubject> subjects;
}

class PracticeOption {
  const PracticeOption({required this.id, required this.title, this.imageUrl});

  final int id;
  final String title;
  final String? imageUrl;
}

class PracticeQuestion {
  const PracticeQuestion({
    required this.id,
    required this.type,
    required this.title,
    this.imageUrl,
    this.difficulty,
    this.pastPapers = const [],
    this.multipleCorrect = false,
    this.options = const [],
    this.saved = false,
  });

  factory PracticeQuestion.fromJson(Map<String, dynamic> j) => PracticeQuestion(
    id: J.integer(j['id']),
    type: J.str(j['type'], 'multiple'),
    title: J.str(j['title']),
    imageUrl: J.strOrNull(j['image_url']),
    difficulty: J.strOrNull(j['difficulty']),
    pastPapers: (j['past_papers'] is List ? j['past_papers'] as List : const []).whereType<String>().toList(),
    multipleCorrect: J.boolean(j['multiple_correct']),
    options: [
      for (final o in J.list(j['options']))
        PracticeOption(id: J.integer(o['id']), title: J.str(o['title']), imageUrl: J.strOrNull(o['image_url'])),
    ],
    saved: J.boolean(j['saved']),
  );

  final int id;

  /// multiple (choose) · numerical (type a number)
  final String type;
  final String title;
  final String? imageUrl;
  final String? difficulty;

  /// "NEET 2021" — past papers it appeared in.
  final List<String> pastPapers;
  final bool multipleCorrect;
  final List<PracticeOption> options;

  /// Saved to study later, when it was served.
  final bool saved;

  bool get numerical => type == 'numerical';
}

/// What checking an answer says.
class PracticeCheck {
  const PracticeCheck({
    required this.correct,
    this.correctOptionIds = const {},
    this.correctValue,
    this.explanation,
    required this.progress,
  });

  factory PracticeCheck.fromJson(Map<String, dynamic> j) => PracticeCheck(
    correct: J.boolean(j['correct']),
    correctOptionIds: {
      for (final id in (j['correct_option_ids'] is List ? j['correct_option_ids'] as List : const [])) J.integer(id),
    },
    correctValue: j['correct_numerical_value'] is num ? (j['correct_numerical_value'] as num).toDouble() : null,
    explanation: J.strOrNull(j['explanation']),
    progress: PracticeProgress.fromJson(J.map(j['progress'])),
  );

  final bool correct;
  final Set<int> correctOptionIds;
  final double? correctValue;
  final String? explanation;
  final PracticeProgress progress;
}

/// Which questions a sitting serves: past-paper questions only, and one difficulty
/// (easy · medium · hard). Default is every question.
class PracticeFilter {
  const PracticeFilter({this.pastPapers = false, this.difficulty});

  final bool pastPapers;
  final String? difficulty;

  bool get any => pastPapers || difficulty != null;

  /// "previous-year, hard" — for the "none match" note.
  String get describe => [if (pastPapers) 'previous-year', ?difficulty].join(', ');
}

/// The daily practice goal: questions answered today against the target, and the streak of days
/// the target was met (the server counts on the academy's calendar).
class PracticeGoal {
  const PracticeGoal({required this.target, required this.answeredToday, required this.streak, this.week = const []});

  factory PracticeGoal.fromJson(Map<String, dynamic> j) => PracticeGoal(
    target: J.integer(j['daily_target']),
    answeredToday: J.integer(j['answered_today']),
    streak: J.integer(j['streak']),
    week: [
      for (final d in J.list(j['last_7_days']))
        (
          date: DateTime.tryParse(J.str(d['date'])) ?? DateTime.now(),
          answered: J.integer(d['answered']),
          met: J.boolean(d['met']),
        ),
    ],
  );

  final int target;
  final int answeredToday;
  final int streak;

  /// Oldest first, today last.
  final List<({DateTime date, int answered, bool met})> week;

  bool get metToday => target > 0 && answeredToday >= target;
  int get left => (target - answeredToday).clamp(0, target);
  double get todayShare => target == 0 ? 0 : (answeredToday / target).clamp(0, 1).toDouble();
}

class PracticeApi {
  PracticeApi(this._dio);

  final Dio _dio;

  static Map<String, dynamic> _data(Response<Object?> r) => J.map(J.map(r.data)['data']);

  Future<List<PracticeExam>> exams() async =>
      J.list(_data(await _dio.get<Object?>(_base))['exams']).map(PracticeExam.fromJson).toList();

  /// Null question: nothing (left) to practise — e.g. every mistake has been put right.
  Future<({PracticeQuestion? question, PracticeProgress progress})> next(
    int chapterId, {
    bool mistakes = false,
    List<int> skip = const [],
    PracticeFilter filter = const PracticeFilter(),
    int? topicId,
    bool saved = false,
  }) async {
    final j = _data(
      await _dio.get<Object?>(
        '$_base/chapters/$chapterId/next',
        queryParameters: {
          if (mistakes) 'mistakes': 1,
          if (topicId != null) 'topic_id': topicId,
          if (saved) 'saved': 1,
          if (skip.isNotEmpty) 'skip[]': skip,
          if (filter.pastPapers) 'past_papers': 1,
          if (filter.difficulty != null) 'difficulty': filter.difficulty,
        },
      ),
    );
    final q = j['question'];
    return (
      question: q is Map ? PracticeQuestion.fromJson(J.map(q)) : null,
      progress: PracticeProgress.fromJson(J.map(j['progress'])),
    );
  }

  /// Save a question to study later, or unsave it.
  Future<void> setSaved(int questionId, bool saved) async {
    final path = '$_base/questions/$questionId/save';
    saved ? await _dio.put<Object?>(path) : await _dio.delete<Object?>(path);
  }

  /// [dontKnow]: no answer — the server shows the right one and counts it a mistake.
  Future<PracticeCheck> answer(int questionId, {List<int>? optionIds, double? value, bool dontKnow = false}) async =>
      PracticeCheck.fromJson(
        _data(
          await _dio.post<Object?>(
            '$_base/questions/$questionId/answer',
            data: {
              if (optionIds != null) 'option_ids': optionIds,
              if (value != null) 'value': value,
              if (dontKnow) 'dont_know': true,
            },
          ),
        ),
      );

  Future<PracticeGoal> goal() async => PracticeGoal.fromJson(_data(await _dio.get<Object?>('$_base/goal')));

  Future<void> setGoal(int target) => _dio.put<Object?>('$_base/goal', data: {'daily_target': target});
}

/// Targets offered when changing the goal.
const practiceGoalChoices = [10, 20, 30, 50];

final practiceApiProvider = Provider<PracticeApi>((ref) => PracticeApi(ref.read(studentDioProvider)));

final practiceGoalProvider = FutureProvider.autoDispose<PracticeGoal>((ref) => ref.read(practiceApiProvider).goal());

final practiceExamsProvider = FutureProvider.autoDispose<List<PracticeExam>>(
  (ref) => ref.read(practiceApiProvider).exams(),
);
