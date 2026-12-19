import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../workspace/presentation/discovery_screen.dart';
import '../../workspace/presentation/downloads_screen.dart';
import '../../workspace/presentation/notifications_screen.dart';
import '../../workspace/presentation/sales_screen.dart';
import '../../workspace/presentation/community_screen.dart';
import '../fees/fees_screen.dart';
import '../practice/practice_screen.dart';
import '../profile/student_profile_screen.dart';
import '../study_plan/study_plan_screen.dart';

/// Opens the student's ☰ menu from any tab (the Home header's ☰ button).
final studentShellScaffoldKey = GlobalKey<ScaffoldState>();

/// The ☰ menu: everything that isn't a bottom tab. Rows follow the same module rules as the
/// Account tab, so an institute without a module never sees its row.
class StudentMenuDrawer extends ConsumerWidget {
  const StudentMenuDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);

    Widget row(IconData icon, String title, Widget page) => ListTile(
      leading: Icon(icon, color: workspaceBlue),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      onTap: () {
        final nav = Navigator.of(context);
        nav.pop(); // close the menu first, so Back returns to the tab
        nav.push<void>(MaterialPageRoute(builder: (_) => page));
      },
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .8, color: Color(0xFF6B7280)),
      ),
    );

    return Drawer(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  CircleAvatar(radius: 24, child: Text(me?.initials ?? 'S')),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          me?.displayName ?? 'Student',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          me?.tenant.name ?? '',
                          style: const TextStyle(color: Color(0xFF53627B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            heading('LEARNING'),
            // Tests is a bottom tab; Community moved here to keep the tab bar at five.
            if (me?.hasModule('module.forum') == true)
              row(Icons.forum_outlined, 'Community', const CommunityScreen()),
            if (me?.hasModule('module.study_plan') == true)
              row(Icons.route_outlined, 'My study plan', const StudyPlanScreen()),
            if (me?.hasModule('feature.quiz.chapter_practice') == true)
              row(Icons.fitness_center_rounded, 'Practice', const PracticeScreen()),
            row(Icons.download_for_offline_outlined, 'Downloads', const DownloadsScreen()),
            row(Icons.explore_outlined, 'Explore courses', const DiscoveryScreen()),
            heading('FEES'),
            // The fee APIs sit behind module.lms on the server.
            if (me?.hasModule('module.lms') == true)
              row(Icons.account_balance_wallet_outlined, 'Fees & payments', const FeesScreen()),
            row(Icons.receipt_long_outlined, 'Payment receipts', const SalesScreen()),
            heading('ACCOUNT'),
            row(Icons.notifications_outlined, 'Notifications', const NotificationsScreen()),
            row(Icons.manage_accounts_outlined, 'Profile & security', const StudentProfileScreen()),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
              title: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
              onTap: () => confirmAndLogOut(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}
