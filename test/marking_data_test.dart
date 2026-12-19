import 'package:edveo/features/teacher_standalone/more/quizzes/marking/marking_data.dart';
import 'package:flutter_test/flutter_test.dart';

// Shapes follow backend EloquentGradingQueueQuery.
void main() {
  Map<String, dynamic> row(int response, int result, {Map<String, dynamic>? ai}) => {
        'response_id': response,
        'result_id': result,
        'question_id': 1,
        'student_id': 7,
        'student_name': '',
        'student_answer': null,
        'answer_images': ['answers/1.jpg', 'https://x/2.jpg'],
        'answer_sheet': ['/sheets/p1.jpg'],
        'question_max_marks': '5',
        'marking_points': [
          {'description': 'Names the law', 'marks': 3, 'alternatives': ['Newton I'], 'wrong_answers': []},
        ],
        if (ai != null) 'ai_evaluation': ai,
      };

  test('queue rows group into papers in order; files become CDN links', () {
    final papers = papersOf([
      MarkItem.fromJson(row(1, 10)),
      MarkItem.fromJson(row(2, 11)),
      MarkItem.fromJson(row(3, 10)),
    ]);
    expect(papers.map((p) => p.resultId), [10, 11]);
    expect(papers.first.items.map((i) => i.responseId), [1, 3]);
    expect(papers.first.student, 'Student 7');
    final i = papers.first.items.first;
    expect(i.photos, ['https://cdn.edveo.co/answers/1.jpg', 'https://x/2.jpg']);
    expect(i.sheet, ['https://cdn.edveo.co/sheets/p1.jpg']);
    expect(i.maxMarks, 5);
    expect(i.checklist.single.alternatives, ['Newton I']);
    expect(i.ai, isNull);
  });

  test('by question: every paper\'s answer to one question together, in queue order', () {
    final papers = papersOf([
      MarkItem.fromJson({...row(1, 10), 'question_id': 1}),
      MarkItem.fromJson({...row(2, 10), 'question_id': 2}),
      MarkItem.fromJson({...row(3, 11), 'question_id': 1}),
    ]);
    expect(byQuestion(papers).map((q) => q.map((i) => i.responseId).toList()), [
      [1, 3],
      [2],
    ]);
  });

  test('marked result detail gives only marked written answers, with marks and note to change', () {
    // Shape of backend EloquentGetQuizResultQuery (finalised result).
    final items = markedWrittenAnswers({
      'id': 10,
      'user_id': 7,
      'answer_sheet': [
        {'path': 'sheets/p1.jpg', 'url': 'https://r2/sheets/p1.jpg'},
      ],
      'responses': [
        {
          'response_id': 5,
          'question_id': 1,
          'answer_data': 'Force is mass times acceleration',
          'marks_awarded': 3.0,
          'evaluator_feedback': 'Good',
          'answer_images': [
            {'path': 'a/1.jpg', 'url': 'https://r2/a/1.jpg'},
          ],
          'question': {'title': 'State the law', 'type': 'descriptive', 'grade': 5.0},
        },
        // An MCQ, an unmarked written answer and an unanswered one are left out.
        {'response_id': 6, 'question_id': 2, 'marks_awarded': 1.0, 'question': {'type': 'multiple', 'grade': 1.0}},
        {'response_id': 7, 'question_id': 3, 'marks_awarded': null, 'question': {'type': 'descriptive', 'grade': 2.0}},
        {'response_id': null, 'question_id': 4, 'marks_awarded': null, 'question': {'type': 'descriptive', 'grade': 2.0}},
      ],
    }, 'Asha K');
    final i = items.single;
    expect(i.responseId, 5);
    expect(i.studentName, 'Asha K');
    expect(i.answer, 'Force is mass times acceleration');
    expect(i.photos, ['https://r2/a/1.jpg']);
    expect(i.sheet, ['https://r2/sheets/p1.jpg']);
    expect(i.maxMarks, 5);
    expect(i.marksAwarded, 3);
    expect(i.feedback, 'Good');
  });

  test('results list: only passed or failed papers take a re-mark', () {
    MarkedPaper paper(String status) => MarkedPaper.fromJson({
          'id': 1,
          'status': status,
          'user_grade': '4.00',
          'user': {'first_name': 'Asha', 'last_name': null},
        });
    expect(paper('passed').marked, isTrue);
    expect(paper('failed').marked, isTrue);
    expect(paper('waiting').marked, isFalse);
    expect(paper('partially_graded').marked, isFalse);
    expect(paper('passed').student, 'Asha');
    expect(paper('passed').score, 4);
  });

  test('results row: website status labels and minutes taken only once handed in', () {
    final done = MarkedPaper.fromJson({
      'id': 2,
      'status': 'partially_graded',
      'started_at': '2026-12-09T10:00:00Z',
      'submitted_at': '2026-12-09T10:42:20Z',
    });
    expect(done.statusLabel, 'Awaiting marks');
    expect(done.minutes, 42);

    final open = MarkedPaper.fromJson({'id': 3, 'status': 'waiting', 'started_at': '2026-12-09T10:00:00Z'});
    expect(open.statusLabel, 'In progress');
    expect(open.minutes, isNull);
    expect(resultFilters.keys, [null, 'partially_graded', 'passed', 'failed', 'waiting']);
  });

  test('AI suggestion is usable only when ready or needing the teacher', () {
    MarkItem withAi(String status) => MarkItem.fromJson(row(1, 10, ai: {
          'status': status,
          'total': 2.5,
          'points': [
            {'verdict': 'partly', 'marks': 1.5, 'evidence': 'F = ma'},
          ],
        }));
    expect(withAi('ready').ai!.usable, isTrue);
    expect(withAi('needs_teacher').ai!.usable, isTrue);
    expect(withAi('queued').ai!.usable, isFalse);
    expect(withAi('queued').ai!.queued, isTrue);
    expect(withAi('ready').ai!.pointMarks, [1.5]);
    expect(withAi('ready').ai!.evidence, ['F = ma']);
  });

  test('all-quizzes summary row reads the backend grading-summary', () {
    final q = QuizToMark.fromJson({
      'quiz_id': 4,
      'title': 'Physics',
      'papers': 2,
      'answers': '5',
      'ai_queued': 1,
      'oldest_submitted_at': '2026-12-01 09:30:00',
    });
    expect([q.quizId, q.papers, q.answers, q.aiQueued], [4, 2, 5, 1]);
    expect(q.oldest?.day, 1);
    expect(QuizToMark.fromJson(const {}).oldest, isNull);
  });

  test('half marks match the server: half, rounded down to the half mark', () {
    expect(partlyMarks(3), 1.5);
    expect(partlyMarks(1), 0.5);
    expect(partlyMarks(2.5), 1);
  });
}
