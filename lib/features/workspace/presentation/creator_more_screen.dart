import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/links.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../student/profile/student_profile_screen.dart' show confirmAndLogOut;
import '../../teacher_standalone/more/intelligence/intelligence_data.dart';
import '../../teacher_standalone/more/intelligence/intelligence_screen.dart';
import '../../teacher_standalone/more/presentation/file_manager_screen.dart';
import '../../teacher_standalone/more/quizzes/marking/marking_data.dart';
import '../../teacher_standalone/more/quizzes/marking/marking_screen.dart';
import '../../teacher_standalone/more/presentation/more_screen.dart';
import '../../teacher_standalone/more/quizzes/presentation/quiz_list_screen.dart';
import 'community_screen.dart';
import 'notifications_screen.dart';
import 'sales_screen.dart';

class CreatorMoreScreen extends ConsumerWidget {
  const CreatorMoreScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final toMark = me?.hasCapability('quiz.view') == true
        ? ref.watch(markingSummaryProvider).valueOrNull
        : null;
    final papers = toMark?.fold<int>(0, (n, q) => n + q.papers) ?? 0;
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          WorkspaceCard(
            child: Row(
              children: [
                CircleAvatar(child: Text(me?.initials ?? 'E')),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        me?.displayName ?? 'Creator',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        me?.tenant.name ?? 'Your academy',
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
                if (me?.hasCapability('fee.view') == true ||
                    me?.hasCapability('billing.view') == true)
                  _row(
                    context,
                    Icons.receipt_long_outlined,
                    'Sales & payments',
                    'Receipts and managed settlements',
                    const SalesScreen(),
                  ),
                if (me?.hasModule('module.forum') == true)
                  _row(
                    context,
                    Icons.forum_outlined,
                    'Community',
                    'Course discussions and student doubts',
                    const CommunityScreen(creator: true),
                  ),
                if (me?.hasCapability('quiz.view') == true)
                  _row(
                    context,
                    Icons.quiz_outlined,
                    'Quizzes',
                    'Create, publish and see results',
                    const QuizListScreen(),
                  ),
                // Only when the server lets this teacher read the marking list.
                if (toMark != null)
                  _row(
                    context,
                    Icons.rate_review_outlined,
                    'Mark answers',
                    papers == 0 ? 'Nothing waiting' : '$papers ${papers == 1 ? 'paper' : 'papers'} waiting',
                    const MarkingSummaryScreen(),
                    onBack: () => ref.invalidate(markingSummaryProvider),
                  ),
                if (canUseIntelligence(me))
                  _row(
                    context,
                    Icons.insights_outlined,
                    'Student intelligence',
                    'Who is falling behind, and where',
                    const IntelligenceScreen(),
                  ),
                if (me?.hasCapability('course.edit') == true ||
                    me?.hasCapability('course.create') == true)
                  _row(
                    context,
                    Icons.perm_media_outlined,
                    'Files',
                    'Videos and documents for your courses',
                    const FileManagerScreen(),
                  ),
                _row(
                  context,
                  Icons.notifications_outlined,
                  'Notifications',
                  'Keep up with your academy',
                  const NotificationsScreen(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          WorkspaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  leading: const Icon(Icons.share_outlined, color: workspaceBlue),
                  title: const Text('Share your academy', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Send your website link on WhatsApp and more', style: TextStyle(fontSize: 12)),
                  onTap: () => shareAcademy(context),
                ),
                _row(
                  context,
                  Icons.settings_outlined,
                  'Account & settings',
                  'Password, notifications, plan, delete account',
                  const StandaloneMoreScreen(),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  leading: const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
                  title: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                  onTap: () => confirmAndLogOut(context, ref),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    Widget page, {
    VoidCallback? onBack,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
    leading: Icon(icon, color: workspaceBlue),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
    trailing: const Icon(Icons.chevron_right),
    onTap: () async {
      await pushWorkspace(context, page);
      onBack?.call();
    },
  );
}
