import 'package:edveo/features/student/study_plan/study_plan_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a plan reads its days, today and the topics it was picked from', () {
    final p = StudyPlan({
      'title': 'Fix Physics basics',
      'task_count': 3,
      'tasks_completed': 1,
      'current_day_number': 2,
      'pace': {'state': 'slipping', 'days_behind': 1},
      'days': [
        {'day_number': 1, 'focus_title': 'Units', 'estimated_minutes': 30, 'tasks': [{'id': 1, 'task_text': 'Read', 'task_type': 'manual', 'is_done': true}]},
        {'day_number': 2, 'focus_title': 'Vectors', 'estimated_minutes': 40, 'tasks': [
          {'id': 2, 'task_text': 'Watch', 'task_type': 'course_file', 'is_done': false},
          {'id': 3, 'task_text': 'Test', 'task_type': 'quiz', 'is_done': false},
        ]},
      ],
      'selection_snapshot': [
        {'topic_id': 9, 'chapter_id': 4, 'topic_name': 'Vectors', 'subject_name': 'Physics', 'chapter_name': 'Motion', 'mastery_level': 'weak', 'reason': '2 of 8 right'},
      ],
    });
    expect(p.today!.focus, 'Vectors');
    expect(p.today!.tasks.where((t) => !t.done).length, 2);
    expect(p.topics.single.where, 'Physics · Motion');
    expect(p.daysBehind, 1);
  });
}
