import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:edveo/features/student/exams/presentation/cbt.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:flutter_test/flutter_test.dart';

// Shapes follow backend StudentQuizController (attempt, result) and the website's answer format.
void main() {
  test('answered means a real answer in any of the website formats', () {
    expect(isAnswered(null), isFalse);
    expect(isAnswered('  '), isFalse);
    expect(isAnswered('4.5'), isTrue);
    expect(isAnswered(12), isTrue); // single choice option id
    expect(isAnswered(false), isTrue); // true/false answered "False"
    expect(isAnswered({'3': false}), isFalse); // multi choice, all unticked
    expect(isAnswered({'3': true}), isTrue);
    expect(isAnswered({'9': ''}), isFalse); // match, nothing chosen
    expect(isAnswered({'9': 'Paris'}), isTrue);
  });

  test('attempt reads questions, sections and the saved draft', () {
    final a = ExamAttempt.fromJson({
      'result': {
        'id': 5,
        'started_at': '2026-11-27T10:00:00+00:00',
        'draft_answers': {'101': 7, 'x': 1, '102': null},
      },
      'questions': [
        {
          'question_id': 101,
          'question_version': {
            'title': r'What is $x^2$ at x=2?',
            'type': 'mcq_single',
            'grade': '4',
            'section': {'title': 'Physics', 'instructions': 'Read the passage'},
            'options': [
              {'id': 7, 'title': '4'},
              {'id': 8, 'title': '2'},
            ],
          },
        },
        {
          'question_id': 102,
          'question_version': {
            'type': 'match_following',
            'pairs': [
              {'id': 2, 'left_text': 'B', 'right_text': 'b', 'sort_order': 2},
              {'id': 1, 'left_text': 'A', 'right_text': 'a', 'sort_order': 1},
            ],
          },
        },
      ],
    });

    expect(a.startedAt, DateTime.utc(2026, 11, 27, 10));
    expect(a.draft, {101: 7});
    final q = a.questions.first;
    expect(q.marks, 4);
    expect(q.section, 'Physics');
    expect(q.sectionNote, 'Read the passage');
    expect(q.options.map((o) => o.id), [7, 8]);
    expect(a.questions.last.match, isTrue);
    expect(a.questions.last.pairs.map((p) => p.left), ['A', 'B']);
  });

  test('result review describes answers and the right one', () {
    final r = ExamResult.fromJson({
      'status': 'passed',
      'total_score': 3,
      'is_passed': true,
      'time_taken_seconds': 95,
      'responses': [
        {
          'answered': true,
          'answer_data': {'7': true, '8': true},
          'is_correct': false,
          'marks_awarded': -1,
          'question': {
            'title': 'Pick primes',
            'options': [
              {'id': 7, 'title': '2', 'is_correct': true},
              {'id': 8, 'title': '<p>4</p>', 'is_correct': false},
              {'id': 9, 'title': '3', 'is_correct': true},
            ],
          },
        },
        {'answered': false, 'answer_data': null, 'is_correct': null},
      ],
    });

    expect(r.awaitingGrading, isFalse);
    expect(r.wrongCount, 1);
    expect(r.skippedCount, 1);
    final q = r.responses.first.question!;
    expect(q.describe(r.responses.first.answer, examPlainText), '2, 4');
    expect(q.correctAnswer(examPlainText), '2, 3');
    expect(r.responses.last.question, isNull);
  });

  test('attempt reads saved written answers and answer-sheet pages; exam reads its paper', () {
    final a = ExamAttempt.fromJson({
      'result': {
        'answer_sheet': [
          {'path': 'sheets/1.jpg', 'url': 'https://cdn/1.jpg'},
        ],
      },
      'questions': const [],
      'answers': [
        {
          'question_id': 31,
          'text_response': 'Newton',
          'answer_images': [
            {'path': 'a/1.jpg', 'url': 'https://cdn/a1.jpg'},
          ],
        },
        {'question_id': 32, 'text_response': null},
      ],
    });
    expect(a.sheet.single.path, 'sheets/1.jpg');
    expect(a.written[31]!.text, 'Newton');
    expect(a.written[31]!.images.single.url, 'https://cdn/a1.jpg');
    expect(a.written[32]!.isEmpty, isTrue);

    final e = Exam.fromJson({
      'answer_mode': 'answer_sheet',
      'upload_minutes': 10,
      'question_paper': [
        {'name': 'Paper', 'url': 'https://cdn/p.pdf'},
        {'name': 'No link'},
      ],
    });
    expect(e.answerSheet, isTrue);
    expect(e.uploadMinutes, 10);
    expect(e.paper.map((p) => p.url), ['https://cdn/p.pdf']);
  });

  test('CBT: sections in paper order, NTA statuses and the marking scheme', () {
    Map<String, dynamic> q(int id, Map<String, dynamic>? section) => {
          'question_id': id,
          'question_version': {'type': 'mcq_single', if (section != null) 'section': section},
        };
    final a = ExamAttempt.fromJson({
      'result': const {},
      'questions': [
        q(1, {'id': 10, 'title': 'Physics', 'resolved_negative_marking': 1, 'resolved_time_minutes': 60}),
        q(2, {'id': 20, 'title': 'Chemistry'}),
        q(3, {'id': 10, 'title': 'Physics'}),
        q(4, null),
      ],
    });
    final s = cbtSections(a.questions);
    expect(s.map((x) => x.title), ['Physics', 'Chemistry', 'General']);
    expect(s.first.indexes, [0, 2]);
    expect(s.first.negative, 1);
    expect(s.first.minutes, 60);

    expect(cbtStatus(visited: false, answered: true, marked: true), CbtStatus.notVisited);
    expect(cbtStatus(visited: true, answered: true, marked: true), CbtStatus.answeredMarked);
    expect(cbtStatus(visited: true, answered: false, marked: false), CbtStatus.notAnswered);
    final stats = CbtStats('P', [CbtStatus.answered, CbtStatus.answeredMarked, CbtStatus.notVisited, CbtStatus.marked]);
    expect([stats.answeredAll, stats.unansweredAll, stats.markedAll], [2, 1, 2]);

    expect(markingScheme(4, 1), '+4 / −1');
    expect(markingScheme(4, null), '+4');
    expect(Exam.fromJson({'quiz_type': 'pyq'}).cbt, isTrue);
    expect(Exam.fromJson({'enable_cbt_mode': true}).cbt, isTrue);
    expect(Exam.fromJson({'quiz_type': 'practice_quiz'}).cbt, isFalse);
    expect(Exam.fromJson(const {}).cbt, isFalse); // no type is not a mock test
  });

  test('result history: pages from meta or beside data; unsubmitted rows dropped', () {
    final p = ExamHistoryPage.fromBody({
      'data': [
        {
          'result_id': 9,
          'quiz_id': 3,
          'quiz_title': 'Mock 1',
          'score': '30',
          'total_mark': 40,
          'is_passed': true,
          'submitted_at': '2026-12-01T10:00:00Z',
        },
        {'result_id': 10, 'quiz_id': 3, 'status': 'waiting', 'submitted_at': '2026-12-02T10:00:00Z'},
        {'result_id': 11, 'quiz_id': 4}, // started, never handed in
      ],
      'meta': {'current_page': 1, 'last_page': 3},
    }, 1);
    expect(p.items.map((a) => a.resultId), [9, 10]);
    expect(p.items.first.percent, 75);
    expect(p.items.last.awaitingGrading, isTrue);
    expect(p.hasMore, isTrue);
    expect(ExamHistoryPage.fromBody({'data': const [], 'current_page': 2, 'last_page': 2}, 2).hasMore, isFalse);
  });

  test('countdown uses the website format', () {
    expect(countdown(const Duration(minutes: 5, seconds: 3)), '00:05:03');
    expect(countdown(const Duration(days: 1, hours: 2, minutes: 14)), '1d 2h 14m');
    expect(countdown(const Duration(seconds: -4)), '00:00:00');
  });

  test('OR choice: both questions of the pair say answer only one; others say nothing', () {
    Map<String, Object?> q(int id, [int? orOf]) => {
      'question_id': id,
      'question_version': {'id': id, 'title': 'Q$id', 'type': 'descriptive', 'or_of': orOf},
    };
    final qs = [q(10), q(11), q(12, 11), q(13)].map(ExamQuestion.fromJson).toList();

    const note = 'OR choice: answer either Question 2 or Question 3, not both. Only one of them is marked.';
    expect(orChoiceNote(qs, 1), note);
    expect(orChoiceNote(qs, 2), note);
    expect(orChoiceNote(qs, 0), isNull);
    expect(orChoiceNote(qs, 3), isNull);
  });
}
