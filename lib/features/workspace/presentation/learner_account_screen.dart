import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../student/exams/presentation/student_exams_screen.dart';
import '../../student/fees/fees_screen.dart';
import '../../student/practice/practice_screen.dart';
import '../../student/profile/student_profile_screen.dart';
import 'discovery_screen.dart';
import 'notifications_screen.dart';
import 'sales_screen.dart';
import 'downloads_screen.dart';

class LearnerAccountScreen extends ConsumerWidget {
  const LearnerAccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          WorkspaceCard(
            child: Row(
              children: [
                CircleAvatar(radius: 26, child: Text(me?.initials ?? 'L')),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        me?.displayName ?? 'Learner',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        me?.tenant.name ?? '',
                        style: const TextStyle(color: Color(0xFF53627B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          WorkspaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _row(
                  context,
                  Icons.explore_outlined,
                  'Explore courses',
                  const DiscoveryScreen(),
                ),
                if (me?.hasModule('module.exams') == true)
                  _row(
                    context,
                    Icons.quiz_outlined,
                    'Tests',
                    const StudentExamsScreen(),
                  ),
                if (me?.hasModule('feature.quiz.chapter_practice') == true)
                  _row(
                    context,
                    Icons.fitness_center_rounded,
                    'Practice',
                    const PracticeScreen(),
                  ),
                _row(
                  context,
                  Icons.download_for_offline_outlined,
                  'Downloads',
                  const DownloadsScreen(),
                ),
                if (me?.hasModule('module.lms') == true)
                  _row(
                    context,
                    Icons.account_balance_wallet_outlined,
                    'Fees & payments',
                    const FeesScreen(),
                  ),
                _row(
                  context,
                  Icons.receipt_long_outlined,
                  'Payment receipts',
                  const SalesScreen(),
                ),
                _row(
                  context,
                  Icons.notifications_outlined,
                  'Notifications',
                  const NotificationsScreen(),
                ),
                _row(
                  context,
                  Icons.manage_accounts_outlined,
                  'Profile & security',
                  const StudentProfileScreen(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, Widget page) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        leading: Icon(icon, color: workspaceBlue),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => pushWorkspace(context, page),
      );
}
