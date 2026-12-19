import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/presentation/me_providers.dart';
import '../courses/presentation/courses_screen.dart';
import '../../workspace/presentation/creator_home_screen.dart';
import '../../workspace/presentation/creator_more_screen.dart';
import '../../workspace/presentation/audience_screen.dart';
import '../../workspace/presentation/live_classes_screen.dart';

class StandaloneTeacherShell extends ConsumerWidget {
  const StandaloneTeacherShell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final selected = ref.watch(creatorTabProvider);
    final pages = <({int id, String label, IconData icon, Widget page})>[
      (
        id: 0,
        label: 'Home',
        icon: Icons.home_outlined,
        page: const CreatorHomeScreen(),
      ),
      if (me?.hasCapability('course.view') == true)
        (
          id: 1,
          label: 'Courses',
          icon: Icons.auto_stories_outlined,
          page: const StandaloneTeacherCoursesScreen(),
        ),
      if (me?.hasModule('module.live_sessions') == true &&
          me?.hasCapability('live_session.view') == true)
        (
          id: 2,
          label: 'Live',
          icon: Icons.videocam_outlined,
          page: const LiveClassesScreen(creator: true),
        ),
      if (me?.hasCapability('students.view') == true ||
          me?.hasCapability('lead_management.view') == true)
        (
          id: 3,
          label: 'Students',
          icon: Icons.people_outline,
          page: const AudienceScreen(),
        ),
      (
        id: 4,
        label: 'More',
        icon: Icons.grid_view_outlined,
        page: const CreatorMoreScreen(),
      ),
    ];
    final index = pages.indexWhere((p) => p.id == selected);
    return Scaffold(
      body: IndexedStack(
        index: index < 0 ? 0 : index,
        children: [
          for (final p in pages)
            KeyedSubtree(key: ValueKey(p.id), child: p.page),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index < 0 ? 0 : index,
        onDestinationSelected: (i) =>
            ref.read(creatorTabProvider.notifier).state = pages[i].id,
        destinations: [
          for (final p in pages)
            NavigationDestination(icon: Icon(p.icon), label: p.label),
        ],
      ),
    );
  }
}
