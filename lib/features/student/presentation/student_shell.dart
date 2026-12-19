import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/presentation/me_providers.dart';
import '../../student_home/presentation/student_home_screen.dart';
import '../courses/presentation/student_courses_screen.dart';
import '../../workspace/presentation/live_classes_screen.dart';
import '../exams/presentation/student_exams_screen.dart';
import '../../workspace/presentation/learner_account_screen.dart';
import '../purchase/course_purchase.dart';
import 'student_menu_drawer.dart';

// Stable destination IDs: home cards can open My Learning independently of optional tabs.
// 0 Home, 1 My Learning, 2 Live, 4 Account, 5 Tests (3 was Community, now in the menu).
final studentShellTabProvider = StateProvider<int>((ref) => 0);

class StudentShell extends ConsumerWidget {
  const StudentShell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final selected = ref.watch(studentShellTabProvider);
    final tabs = <({int id, String label, IconData icon, Widget page})>[
      (
        id: 0,
        label: 'Home',
        icon: Icons.home_outlined,
        page: const StudentHomeScreen(),
      ),
      (
        id: 1,
        label: 'My Learning',
        icon: Icons.play_circle_outline,
        page: const StudentCoursesScreen(),
      ),
      if (me?.hasModule('module.exams') == true)
        (
          id: 5,
          label: 'Tests',
          icon: Icons.quiz_outlined,
          page: const StudentExamsScreen(inTab: true),
        ),
      if (me?.hasModule('module.live_sessions') == true)
        (
          id: 2,
          label: 'Live',
          icon: Icons.videocam_outlined,
          page: const LiveClassesScreen(),
        ),
      // Community lives in the ☰ menu: five tabs is the most that stay readable on a phone.
      (
        id: 4,
        label: 'Account',
        icon: Icons.person_outline,
        page: const LearnerAccountScreen(),
      ),
    ];
    final index = tabs.indexWhere((t) => t.id == selected);
    return ApplePurchaseListener(
      child: Scaffold(
        key: studentShellScaffoldKey,
        drawer: const StudentMenuDrawer(),
        body: IndexedStack(
          index: index < 0 ? 0 : index,
          children: [
            for (final t in tabs)
              KeyedSubtree(key: ValueKey(t.id), child: t.page),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index < 0 ? 0 : index,
          onDestinationSelected: (i) =>
              ref.read(studentShellTabProvider.notifier).state = tabs[i].id,
          destinations: [
            for (final t in tabs)
              NavigationDestination(icon: Icon(t.icon), label: t.label),
          ],
        ),
      ),
    );
  }
}
