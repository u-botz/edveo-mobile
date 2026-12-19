import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart' show studentDioProvider;
import 'package:edveo/features/student/practice/practice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers each practice call with a canned `data` and records what was sent.
Dio _fakeServer(List<RequestOptions> sent) {
  const progress = {'questions': 2, 'answered': 0, 'correct': 0, 'mistakes': 0};
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, handler) {
        sent.add(o);
        final Object data = switch (o.path.split('/practice').last) {
          '' => {
            'exams': [
              {
                'id': 1,
                'name': 'NEET',
                'subjects': [
                  {
                    'id': 2,
                    'name': 'Physics',
                    'chapters': [
                      {'id': 3, 'name': 'Optics', ...progress},
                    ],
                  },
                ],
              },
            ],
          },
          '/goal' => {'daily_target': 20, 'answered_today': 5, 'streak': 2},
          '/chapters/3/next' => {
            'progress': progress,
            'question': {
              'id': 9,
              'type': 'multiple',
              'title': 'Pick the lens',
              'options': [
                {'id': 11, 'title': 'Convex'},
                {'id': 12, 'title': 'Concave'},
              ],
            },
          },
          _ => {
            'correct': false,
            'correct_option_ids': [11],
            'explanation': 'It converges light.',
            'progress': {...progress, 'answered': 1, 'mistakes': 1},
          },
        };
        handler.resolve(Response(requestOptions: o, statusCode: 200, data: jsonDecode(jsonEncode({'data': data}))));
      },
    ),
  );
  return dio;
}

void main() {
  testWidgets('open a chapter, answer wrongly, see the explanation and the sitting summary', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final sent = <RequestOptions>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [studentDioProvider.overrideWithValue(_fakeServer(sent))],
        child: const MaterialApp(home: PracticeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('15 more questions to reach today\'s goal and keep your streak.'), findsOneWidget);

    await tester.tap(find.text('Hard'));
    await tester.tap(find.text('Optics'));
    await tester.pumpAndSettle();
    expect(sent.last.queryParameters, {'difficulty': 'hard'});

    await tester.tap(find.text('Concave'));
    await tester.pump();
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(sent.last.data, {
      'option_ids': [12],
    });
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.text('It converges light.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('This sitting'), findsOneWidget);
  });
}
