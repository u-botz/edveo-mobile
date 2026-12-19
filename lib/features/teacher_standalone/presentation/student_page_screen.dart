import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../students/data/models/student_model.dart';
import '../courses/presentation/course_manage_screen.dart';
import '../more/intelligence/intelligence_data.dart' show canUseIntelligence;
import '../more/intelligence/intelligence_screen.dart' show StudentIntelligenceScreen;
import '../more/study_plan/teacher_study_plan_screen.dart';

/// One student, opened from the Students list: who they are, their courses, and the deeper pages
/// (performance, study plan) when the academy has them. Built from the list row: no extra request.
class StudentPageScreen extends ConsumerWidget {
  const StudentPageScreen({super.key, required this.student});

  final Student student;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = student;
    final me = ref.watch(currentMeProvider);
    final performance = canUseIntelligence(me);
    final plans = canManageStudyPlans(ref);
    final editCourses = me?.hasCapability('course.edit') ?? false;
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: Text(s.fullName)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Row(children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: const Color(0xFFF1EFFB),
              foregroundImage: s.avatarUrl == null ? null : NetworkImage(s.avatarUrl!),
              child: Text(
                s.firstName.isEmpty ? '?' : s.firstName[0].toUpperCase(),
                style: const TextStyle(color: workspaceBlue, fontSize: 22, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.fullName, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: workspaceInk)),
                if (s.earliestEnrolledAt != null)
                  Text('Student since ${DateFormat('d MMM y').format(s.earliestEnrolledAt!.toLocal())}',
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.mail_outline_rounded),
            title: Text(s.email),
            trailing: IconButton(
              tooltip: 'Copy email',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: s.email));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email copied.')));
              },
            ),
          ),
          if (performance)
            _Link(
              icon: Icons.insights_outlined,
              title: 'Performance',
              subtitle: 'Risk, weak areas and topic mastery',
              onTap: () => open(StudentIntelligenceScreen(studentId: s.id, name: s.fullName)),
            ),
          if (plans)
            _Link(
              icon: Icons.route_outlined,
              title: 'Study plan',
              subtitle: 'Make, assign and follow their plan',
              onTap: () => open(TeacherStudyPlanScreen(studentId: s.id, name: s.fullName)),
            ),
          const SizedBox(height: 18),
          Text('Courses (${s.enrolledCourses.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: workspaceInk)),
          if (s.enrolledCourses.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Not in any course yet.', style: TextStyle(color: Color(0xFF6B7280))),
            ),
          for (final c in s.enrolledCourses)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined, color: workspaceBlue),
              title: Text(c.title),
              // The course screen is the editor: only for teachers the server lets edit.
              trailing: editCourses ? const Icon(Icons.chevron_right_rounded) : null,
              onTap: editCourses ? () => open(CourseManageScreen(courseId: c.id, courseTitle: c.title)) : null,
            ),
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(top: 8),
        color: const Color(0xFFF1EFFB),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ListTile(
          leading: Icon(icon, color: workspaceBlue),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      );
}
