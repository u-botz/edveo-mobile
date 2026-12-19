import 'dart:math';

import 'package:dio/dio.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// "Add from question bank", as the website's Import from bank: published bank questions filtered
// by exam → subject → chapter, difficulty and search; each picked one is added to the quiz with
// POST /question-bank/{id}/add-to-quiz (module feature.quiz.question_bank + quiz_bank.view).

/// Same rule as the website: the bank is offered while the quiz is not live.
/// A profile without the module list (saved by an older app) hides it rather than meeting a 403.
bool canUseBank(MeModel? me, String quizStatus) =>
    me != null &&
    me.entitledModules != null &&
    quizStatus != 'active' &&
    me.hasModule('feature.quiz.question_bank') &&
    me.hasCapability('quiz_bank.view');

class BankQuestion {
  BankQuestion.fromJson(Map<String, dynamic> j)
      : id = J.integer(j['id']),
        title = J.str(j['title']),
        type = J.str(j['type']),
        difficulty = switch (J.str(j['difficulty_level']).trim()) {
          '' => null,
          final d => '${d[0].toUpperCase()}${d.substring(1)}',
        },
        marks = double.tryParse('${j['grade']}') ?? 1,
        isLibrary = J.boolean(j['is_library']);

  final int id;

  /// From the ready-made bank: kept up to date by the platform, edited only through an own copy on the web.
  final bool isLibrary;
  final String title;
  final String type;

  /// "Easy", "Medium", "Hard"; null when the bank has none.
  final String? difficulty;
  final double marks;
}

/// One level of the exam → subject → chapter filter.
class BankLevel {
  const BankLevel(this.id, this.name);
  final int id;
  final String name;
}

class BankFilter {
  const BankFilter({this.examId, this.subjectId, this.chapterId, this.difficulty, this.search = ''});
  final int? examId;
  final int? subjectId;
  final int? chapterId;
  final String? difficulty;
  final String search;

  Map<String, Object> get query => {
        'status': 'published',
        'per_page': 100,
        'exam_id': ?examId,
        'subject_id': ?subjectId,
        'chapter_id': ?chapterId,
        'difficulty': ?difficulty,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      };
}

/// [count] picked at random from [ids] (all of them when there are fewer), as the website's auto-pick.
Set<int> autoPick(List<int> ids, int count, [Random? random]) =>
    ({...ids}.toList()..shuffle(random)).take(max(1, count)).toSet();

class BankApi {
  BankApi(this._dio);
  final Dio _dio;

  /// Newest 100 that match, as on the website.
  Future<List<BankQuestion>> questions(BankFilter f) async {
    final body = J.map((await _dio.get<Object?>('/api/tenant/question-bank', queryParameters: f.query)).data);
    return J.list(body['data']).map(BankQuestion.fromJson).toList();
  }

  /// 'exams'; 'subjects' with {'exam_id': id}; 'chapters' with {'subject_id': id}. None when not allowed.
  Future<List<BankLevel>> levels(String kind, [Map<String, int> parent = const {}]) async {
    try {
      final body = J.map((await _dio.get<Object?>('/api/tenant/admin/exam-hierarchy/$kind',
              queryParameters: {'per_page': 100, ...parent}))
          .data);
      return J
          .list(body['data'])
          .map((e) => BankLevel(J.integer(e['id']), J.strOrNull(e['title']) ?? J.str(e['name'])))
          .toList();
    } on DioException catch (e) {
      // exam.view is a separate permission; without it the bank still works unfiltered.
      if (e.response?.statusCode == 403) return const [];
      rethrow;
    }
  }

  /// Adds each picked question; one refusal (e.g. already in this quiz) does not stop the rest.
  Future<({int added, int failed})> addToQuiz(int quizId, Iterable<int> ids) async {
    var failed = 0;
    for (final id in ids) {
      try {
        await _dio.post<Object?>('/api/tenant/question-bank/$id/add-to-quiz', data: {'quiz_id': quizId});
      } on DioException {
        failed++;
      }
    }
    return (added: ids.length - failed, failed: failed);
  }
}

final bankApiProvider = Provider<BankApi>((ref) => BankApi(ref.read(studentDioProvider)));
