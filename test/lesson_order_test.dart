import 'package:edveo/features/courses/data/models/course_structure_model.dart';
import 'package:edveo/features/teacher_standalone/courses/presentation/course_manage_screen.dart';
import 'package:flutter_test/flutter_test.dart';

LessonStructure _l(int id, int sort) => LessonStructure(id: id, title: 'L$id', sortOrder: sort);

void main() {
  test('moving a lesson hands out the existing sort numbers in the new order', () {
    final before = [_l(1, 2), _l(2, 5), _l(3, 9)];
    final after = [before[1], before[0], before[2]];
    expect(lessonOrder(before, after), [
      {'id': 2, 'type': 'video', 'sort_order': 2},
      {'id': 1, 'type': 'video', 'sort_order': 5},
      {'id': 3, 'type': 'video', 'sort_order': 9},
    ]);
  });

  test('equal sort numbers fall back to 0, 1, 2', () {
    final before = [_l(1, 0), _l(2, 0)];
    expect(lessonOrder(before, before.reversed.toList()).map((e) => e['sort_order']), [0, 1]);
  });
}
