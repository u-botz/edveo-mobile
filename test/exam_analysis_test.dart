import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart' show studentDioProvider;
import 'package:edveo/features/student/exams/data/exam_analysis.dart';
import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_result_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _response(int id, String? subject, String? chapter, {bool? correct, double? marks}) => {
  'question_id': id,
  'answered': correct != null,
  'is_correct': correct,
  'marks_awarded': marks,
  'question': {'title': 'Q$id', 'grade': 4, 'subject': subject, 'chapter': chapter},
};

void main() {
  test('marks lost include negative marking and skips, worst subject first', () {
    final result = ExamResult.fromJson({
      'status': 'failed',
      'question_times': {'1': 30000, '2': 90000},
      'responses': [
        _response(1, 'Physics', 'Optics', correct: true, marks: 4),
        _response(2, 'Physics', 'Waves', correct: false, marks: -1),
        _response(3, 'Chemistry', 'Mole concept'),
        _response(4, 'Chemistry', null),
      ],
    });
    final subjects = analyse(result.responses);

    expect([for (final s in subjects) (s.name, s.lost)], [('Chemistry', 8), ('Physics', 5)]);
    final physics = subjects.last;
    expect((physics.right, physics.wrong, physics.timed, physics.time), (1, 1, 2, const Duration(minutes: 2)));
    expect([for (final c in physics.chapters) (c.name, c.lost)], [('Waves', 5), ('Optics', 0)]);
    expect([for (final c in subjects.first.chapters) c.name], ['Mole concept', 'Other']);
    expect(result.responses[2].time, isNull);
  });

  testWidgets('the result screen opens a subject into its chapters on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, handler) {
            final Object data = o.path.endsWith('/result/2')
                ? {
                    'status': 'failed',
                    'question_times': {'1': 75000},
                    'responses': [_response(1, 'Physics', 'Rotational motion and moment of inertia', correct: false, marks: -1)],
                  }
                : o.path.endsWith('/leaderboard')
                ? <Object>[]
                : {'title': 'Mock 1'};
            handler.resolve(Response(requestOptions: o, statusCode: 200, data: jsonDecode(jsonEncode({'data': data}))));
          },
        ),
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [studentDioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: ExamResultScreen(quizId: 1, resultId: 2)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Where you lost marks'), findsOneWidget);
    expect(find.text('5 lost'), findsOneWidget);
    expect(find.text('Time spent: 1m 15s'), findsOneWidget);
    await tester.tap(find.text('Physics'));
    await tester.pumpAndSettle();
    expect(find.text('Rotational motion and moment of inertia'), findsOneWidget);
  });

  test('nothing to split by when questions carry no subject or chapter', () {
    expect(analyse([ExamResponse.fromJson(_response(1, null, null).cast<String, dynamic>())]), isEmpty);
  });

  test('time adds up across visits and stops while the app is away', () {
    var now = DateTime(2026);
    void pass(int seconds) => now = now.add(Duration(seconds: seconds));
    final clock = QuestionClock(() => now);

    clock.show(1);
    pass(10);
    clock.show(2);
    pass(5);
    clock.pause();
    pass(100); // in another app
    clock.resume();
    pass(1);
    clock.show(1);
    pass(2);
    clock.pause();

    expect(clock.ms, {1: 12000, 2: 6000});
  });
}
