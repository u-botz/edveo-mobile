import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/students/data/models/student_model.dart';
import 'package:edveo/features/teacher_standalone/presentation/student_page_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

MeModel _teacher(List<String> modules, List<String> caps) => MeModel(
      id: '9',
      firstName: 'Maya',
      lastName: 'Shah',
      email: 'maya@example.test',
      role: 'owner',
      tenant: const MeTenantModel(id: 7, name: 'Academy', slug: 'maya', tenantCategory: 'edtech'),
      capabilities: caps,
      entitledModules: modules,
    );

const _student = Student(
  id: 42,
  firstName: 'Anu',
  lastName: 'K',
  email: 'anu@example.test',
  enrolledCourses: [StudentCourse(id: 1, title: 'Physics Plus One', slug: 'physics')],
  totalEnrollments: 1,
);

Future<void> _pump(WidgetTester tester, MeModel me) => tester.pumpWidget(ProviderScope(
      overrides: [currentMeProvider.overrideWith((ref) => me)],
      child: const MaterialApp(home: StudentPageScreen(student: _student)),
    ));

void main() {
  testWidgets('without the modules: details and courses only', (tester) async {
    await _pump(tester, _teacher(['module.courses'], ['course.view']));
    expect(find.text('anu@example.test'), findsOneWidget);
    expect(find.text('Physics Plus One'), findsOneWidget);
    expect(find.text('Performance'), findsNothing);
    expect(find.text('Study plan'), findsNothing);
  });

  testWidgets('with analytics and study plans: both links', (tester) async {
    await _pump(
      tester,
      _teacher(
        ['module.courses', 'module.student_analytics', 'module.study_plan'],
        ['student_analytics.view', 'student.view'],
      ),
    );
    expect(find.text('Performance'), findsOneWidget);
    expect(find.text('Study plan'), findsOneWidget);
  });
}
