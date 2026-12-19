import 'dart:convert';

import 'package:edveo/features/teacher_standalone/more/quizzes/editor/formula_field.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:flutter_test/flutter_test.dart';

// Shapes follow backend QuizResource / QuizQuestionResource and the Update*Request rules.
void main() {
  final quiz = <String, dynamic>{
    'id': 9,
    'title': 'Old',
    'quiz_type': 'mock_test',
    'access_level': 'course_only',
    'is_free': false,
    'course_id': 4,
    'exam_id': 2,
    'pass_mark': '0.00',
    'pass_mark_percent': 40.0,
    'negative_marking': '1.00',
    'time_minutes': 60,
    'certificate': true,
    'show_section_summary': true,
    'access_starts_at': {'utc': '2026-12-10T04:30:00+00:00', 'local': '2026-12-10T10:00:00+05:30'},
    'access_ends_at': null,
    'answer_mode': 'per_question',
    'sections': [
      {'key': 'physics', 'title': 'Physics'},
    ],
    'questions': [
      {'id': 2, 'type': 'numerical', 'title': 'B', 'grade': '4', 'sort_order': 2, 'correct_numerical_value': '9.8'},
      {
        'id': 1,
        'type': 'multiple',
        'title': r'What is $x^2$?',
        'grade': '4.00',
        'sort_order': 1,
        'image_url': 'https://cdn/q.png',
        'section_key': 'physics',
        'options': [
          {'id': 11, 'title': 'a', 'is_correct': true, 'sort_order': 1},
          {'id': 12, 'title': 'b', 'is_correct': false, 'sort_order': 2},
        ],
      },
    ],
  };

  test('the quiz update keeps what the app does not edit and sends the edited fields', () {
    final form = QuizForm.fromQuiz(quiz)
      ..title = 'New title'
      ..minutes = 90;
    final body = quizUpdateBody(quiz, form);
    expect(body['title'], 'New title');
    expect(body['time_minutes'], 90);
    // Kept as loaded: course link, paid flag, certificate, schedule in local time.
    expect(body['course_id'], 4);
    expect(body['is_free'], false);
    expect(body['access_level'], 'course_only');
    expect(body['certificate'], true);
    expect(body['access_starts_at'], '2026-12-10T10:00');
    expect(body['access_ends_at'], isNull);
    expect(body['negative_marking'], 1.0);
    expect(body.containsKey('answer_mode'), isFalse); // written exams only
    expect(body.containsKey('quiz_type'), isFalse); // not changeable
  });

  test('a new quiz uses the website defaults; written exams send their answer mode', () {
    final f = QuizForm(title: ' Unit 1 ', type: 'subjective', answerSheet: true, uploadMinutes: 500, negative: 2);
    final body = f.createBody();
    expect(body['title'], 'Unit 1');
    expect(body['access_level'], 'standalone');
    expect(body['is_free'], true);
    expect(body['answer_mode'], 'answer_sheet');
    expect(body['upload_minutes'], 180);
    expect(body['negative_marking'], isNull); // mock tests and papers only
  });

  test('questions load in paper order and keep pictures, section and option ids on save', () {
    final q = EditableQuiz(quiz);
    expect(q.questions.map((x) => x.id), [1, 2]);
    expect(q.sections.single.key, 'physics');
    expect(q.totalMarks, 8);

    final mcq = q.questions.first..title = 'Edited';
    final body = mcq.body();
    expect(body['title'], 'Edited');
    expect(body['image_url'], 'https://cdn/q.png');
    expect(body['section_key'], 'physics');
    expect(body['grade'], '4');
    expect((body['options'] as List).map((o) => (o as Map)['id']), [11, 12]);
    expect(body['correct_numerical_value'], isNull);
    expect(q.questions.last.answer, 9.8);
  });

  test('a new question goes into the given section; empty options are dropped', () {
    final q = EditQuestion(title: 'Pick one')
      ..options[0].title = 'Yes'
      ..options[0].correct = true
      ..options[1].title = 'No';
    expect(q.problem(), isNull);
    final body = q.body(sectionKey: 'physics');
    expect(body['section_key'], 'physics');
    expect((body['options'] as List).length, 2);
    expect(((body['options'] as List).last as Map)['sort_order'], 2);
  });

  test('a question that is not ready says why', () {
    expect(EditQuestion().problem(), 'Write the question.');
    expect(EditQuestion(title: '<p> </p>').problem(), 'Write the question.');
    expect((EditQuestion(title: 'Q')..options[0].title = 'a').problem(), 'Add at least two options.');
    final noTick = EditQuestion(title: 'Q')
      ..options[0].title = 'a'
      ..options[1].title = 'b';
    expect(noTick.problem(), 'Tick the right answer.');
    expect(EditQuestion(title: 'Q', type: 'numerical').problem(), 'Enter the right number.');
    expect(EditQuestion(title: 'Q', type: 'descriptive', marks: 0).problem(), 'Marks must be more than 0.');
  });

  test('fill in the blank sends every answer as accepted, and MCQ options never carry over', () {
    final q = EditQuestion(title: 'Capital of ____?')
      ..options[0].title = 'Delhi'
      ..options[1].title = 'Mumbai';
    q.setType('fill_in_blank');
    expect(q.options.length, 1);
    expect(q.problem(), 'Add the right answer.');
    q.options[0].title = 'New Delhi';
    q.options.add(EditOption(title: 'delhi'));
    final b = q.body();
    expect(b['options'], [
      {'title': 'New Delhi', 'is_correct': true, 'image_url': null, 'sort_order': 1},
      {'title': 'delhi', 'is_correct': true, 'image_url': null, 'sort_order': 2},
    ]);
    expect(b['pairs'], isEmpty);
    q.setType('multiple');
    expect(q.options.every((o) => o.title.isEmpty && !o.correct), isTrue);
  });

  test('match the following round-trips pairs with their pictures, in order', () {
    final q = EditQuestion.fromJson({
      'id': 3,
      'type': 'match_following',
      'title': 'Match',
      'grade': '2.00',
      'options': [],
      'pairs': [
        {'left_text': 'B', 'right_text': '2', 'left_image_url': null, 'right_image_url': 'r.png', 'sort_order': 2},
        {'left_text': 'A', 'right_text': '1', 'left_image_url': 'l.png', 'right_image_url': null, 'sort_order': 1},
      ],
    });
    expect(q.editable, isTrue);
    expect(q.problem(), isNull);
    final b = q.body();
    expect(b['options'], isEmpty);
    expect(b['pairs'], [
      {'left_text': 'A', 'right_text': '1', 'left_image_url': 'l.png', 'right_image_url': null, 'is_correct': true, 'sort_order': 1},
      {'left_text': 'B', 'right_text': '2', 'left_image_url': null, 'right_image_url': 'r.png', 'is_correct': true, 'sort_order': 2},
    ]);
    q.pairs[1].right = ' ';
    expect(q.problem(), 'Fill both sides of every pair.');
    expect((EditQuestion(title: 'Q')..setType('match_following')).pairs.length, 2);
  });

  test('formulas and formatting are spotted so their code stays behind the LaTeX button', () {
    expect(hasMarkup(r'Find $x$'), isTrue);
    expect(hasMarkup(r'\(a+b\)'), isTrue);
    expect(hasMarkup('<p>Hello</p>'), isTrue);
    expect(hasMarkup('Price is 5 < 6'), isFalse);
    expect(hasMarkup('Plain question'), isFalse);
  });

  test('pictures set or removed in the app are saved; an option picture needs text beside it', () {
    final q = EditQuestion.fromJson({
      'id': 1,
      'type': 'multiple',
      'title': 'Which cell?',
      'grade': 1,
      'image_url': 'https://cdn/old.png',
      'options': [
        {'id': 1, 'title': 'A', 'is_correct': true, 'image_url': null},
        {'id': 2, 'title': 'B', 'is_correct': false, 'image_url': null},
      ],
    });
    expect(q.imageUrl, 'https://cdn/old.png');
    q.imageUrl = null;
    q.options[1].imageUrl = 'https://cdn/b.png';
    final body = q.body();
    expect(body['image_url'], isNull);
    expect((body['options'] as List)[1]['image_url'], 'https://cdn/b.png');

    q.options.add(EditOption(imageUrl: 'https://cdn/c.png'));
    expect(q.problem(), 'Option C has a picture: add a word or two of text too.');
  });

  // The editor's "Leave without saving?" check compares jsonEncode(body()) snapshots.
  test('every question type gives a body that encodes and is stable', () {
    for (final type in typeLabels.keys) {
      final q = EditQuestion()..setType(type);
      final first = jsonEncode(q.body(sectionKey: 's'));
      expect(jsonEncode(q.body(sectionKey: 's')), first, reason: type);
      q.imageUrl = 'https://cdn/q.png'; // a picture alone counts as a change

      expect(jsonEncode(q.body(sectionKey: 's')), isNot(first), reason: type);
    }
  });
}
