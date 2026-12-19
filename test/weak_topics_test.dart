import 'package:edveo/features/student/practice/practice_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('weak topics come before developing ones, worst score first; others are left out', () {
    final exams = [
      PracticeExam.fromJson({
        'id': 1,
        'name': 'NEET',
        'subjects': [
          {
            'id': 2,
            'name': 'Physics',
            'chapters': [
              {
                'id': 3,
                'name': 'Motion',
                'questions': 9,
                'topics': [
                  {'id': 10, 'name': 'Graphs', 'questions': 4, 'mastery': {'level': 'developing', 'correct_pct': 50}},
                  {'id': 11, 'name': 'Vectors', 'questions': 3, 'mastery': {'level': 'weak', 'correct_pct': 40}},
                  {'id': 12, 'name': 'Units', 'questions': 2, 'mastery': {'level': 'weak', 'correct_pct': 20}},
                  {'id': 13, 'name': 'Speed', 'questions': 2, 'mastery': {'level': 'mastered', 'correct_pct': 95}},
                  {'id': 14, 'name': 'New', 'questions': 2, 'mastery': null},
                  {'id': 15, 'name': 'Empty', 'questions': 0, 'mastery': {'level': 'weak', 'correct_pct': 0}},
                ],
              },
            ],
          },
        ],
      }),
    ];
    final list = weakTopics(exams);
    expect(list.map((w) => w.topic.name), ['Units', 'Vectors', 'Graphs']);
    expect(list.first.chapter.id, 3);
    expect(list.first.subject, 'Physics');
  });
}
