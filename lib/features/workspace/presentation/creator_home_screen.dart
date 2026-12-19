import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/links.dart';
import '../../../core/widgets/course_cover.dart';
import '../../../core/widgets/edveo_brand.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../teacher_standalone/home/presentation/providers/home_providers.dart';
import '../../student_home/presentation/widgets/next_class_card.dart' show nextClassCountdown, nextClassEnd;
import '../../teacher_standalone/more/quizzes/marking/marking_data.dart';
import '../../teacher_standalone/more/quizzes/marking/marking_screen.dart';
import '../data/live_classes.dart';
import '../data/workspace_repository.dart';
import 'community_screen.dart';
import 'notifications_screen.dart';
import 'product_editor_screen.dart';
import 'schedule_class_screen.dart';
import 'sales_screen.dart';

final creatorTabProvider = StateProvider<int>((ref) => 0);

class CreatorHomeScreen extends ConsumerWidget {
  const CreatorHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final canViewProducts = me?.hasCapability('course.view') == true;
    final courses = canViewProducts
        ? ref.watch(creatorCoursesProvider)
        : const AsyncValue<List<Map<String, dynamic>>>.data([]);
    // Financial data remains restricted even when the home layout changes.
    final summary = me?.hasCapability('fee.view') == true
        ? ref.watch(homeProvider)
        : null;
    final canCreate = me?.hasCapability('course.create') == true;
    final canLive =
        me?.hasModule('module.live_sessions') == true &&
        (me?.hasCapability('live_session.manage') == true ||
            (me?.hasCapability('live_session.group.host') == true &&
                me?.hasModule('feature.live.webinar') == true));
    final money = NumberFormat.simpleCurrency(name: me?.currency ?? 'INR');
    return Scaffold(
      backgroundColor: workspaceBackground,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            if (summary != null) ref.invalidate(homeProvider);
            ref.invalidate(markingSummaryProvider);
            ref.invalidate(liveClassesProvider(true));
            if (canViewProducts) {
              ref.invalidate(creatorCoursesProvider);
              await ref.read(creatorCoursesProvider.future);
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                children: [
                  const EdveoBrand(height: 25),
                  const Spacer(),
                  IconButton.outlined(
                    tooltip: 'Notifications',
                    onPressed: () =>
                        pushWorkspace(context, const NotificationsScreen()),
                    icon: const Icon(Icons.notifications_outlined, size: 21),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text(
                me?.tenant.name ?? 'Your academy',
                style: const TextStyle(color: Color(0xFF686978), fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                'Hello, ${me?.firstName.trim().isNotEmpty == true ? me!.firstName.trim() : 'teacher'}',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.9,
                  color: workspaceInk,
                ),
              ),
              if (canCreate) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () async {
                    await pushWorkspace(context, const ProductEditorScreen());
                    ref.invalidate(creatorCoursesProvider);
                  },
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Create a course'),
                ),
              ],
              const _TodayCard(),
              if (summary != null) ...[
                const SizedBox(height: 24),
                summary.when(
                  data: (home) => Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: workspaceInk,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              color: Color(0xFFBEB8F7),
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'This month',
                              style: TextStyle(
                                color: Color(0xFFD1D0DE),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          money.format(home.stats.monthEarningsCents / 100),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Divider(color: Color(0xFF383944)),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Icon(
                              Icons.people_outline,
                              size: 18,
                              color: Color(0xFFBEB8F7),
                            ),
                            Text(
                              '${home.stats.activeStudentsCount}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const Text(
                              'active students',
                              style: TextStyle(
                                color: Color(0xFFD1D0DE),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => TextButton.icon(
                    onPressed: () => ref.invalidate(homeProvider),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reload business summary'),
                  ),
                ),
              ],
              if (canViewProducts) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Your courses',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.4,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(creatorTabProvider.notifier).state = 1,
                      child: const Text('View all'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                courses.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => TextButton(
                    onPressed: () => ref.invalidate(creatorCoursesProvider),
                    child: const Text('Reload courses'),
                  ),
                  data: (rows) => rows.isEmpty
                      ? const WorkspaceCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.auto_stories_outlined,
                                color: workspaceBlue,
                              ),
                              SizedBox(height: 14),
                              Text(
                                'Your first course starts here',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Add your lessons, set a price, and get ready to launch.',
                                style: TextStyle(
                                  color: Color(0xFF686978),
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            for (final row in rows.take(2))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _ProductPreview(row: row),
                              ),
                          ],
                        ),
                ),
              ],
              const SizedBox(height: 24),
              const Text(
                'Manage your academy',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 16),
              WorkspaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    if (canLive)
                      _Action(
                        icon: Icons.videocam_outlined,
                        title: 'Schedule a live class',
                        subtitle: 'Teach and connect in real time',
                        onTap: () =>
                            pushWorkspace(context, const ScheduleClassScreen()),
                      ),
                    if (me?.hasModule('module.forum') == true)
                      _Action(
                        icon: Icons.forum_outlined,
                        title: 'Community',
                        subtitle: 'Questions, conversations, and replies',
                        onTap: () => pushWorkspace(
                          context,
                          const CommunityScreen(creator: true),
                        ),
                      ),
                    // Same rule as the More tab's Sales & payments row.
                    if (me?.hasCapability('fee.view') == true ||
                        me?.hasCapability('billing.view') == true)
                      _Action(
                        icon: Icons.receipt_long_outlined,
                        title: 'Sales & payments',
                        subtitle: 'Receipts and settlements',
                        onTap: () =>
                            pushWorkspace(context, const SalesScreen()),
                      ),
                    _Action(
                      icon: Icons.share_outlined,
                      title: 'Share your academy',
                      subtitle: 'Send your website link on WhatsApp and more',
                      onTap: () => shareAcademy(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductPreview extends StatelessWidget {
  const _ProductPreview({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final title = jsonText(row['title'], 'Untitled course');
    final status = jsonText(row['status'], 'draft');
    return WorkspaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.push(
          '/standalone/courses/${jsonInt(row['id'])}/manage',
          extra: {'title': title},
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 80,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: CourseCover(
                    url: row['thumbnail_url'] as String?,
                    aspectRatio: 1,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status == 'published'
                          ? 'PUBLISHED'
                          : status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w700,
                        color: status == 'published'
                            ? const Color(0xFF23745A)
                            : const Color(0xFF686978),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF686978),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The teacher's day: papers waiting to be marked and the next live class.
/// Hidden when neither applies (no permission, nothing waiting, no class coming).
class _TodayCard extends ConsumerWidget {
  const _TodayCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final toMark = me?.hasCapability('quiz.view') == true
        ? ref.watch(markingSummaryProvider).valueOrNull
        : null;
    final papers = toMark?.fold<int>(0, (n, q) => n + q.papers) ?? 0;
    final canSeeLive = me?.hasModule('module.live_sessions') == true &&
        me?.hasCapability('live_session.view') == true;
    final now = DateTime.now();
    final next = canSeeLive
        ? (ref.watch(liveClassesProvider(true)).valueOrNull ?? const <LiveClass>[])
            .where((c) => !c.ended && c.startsAt != null && now.isBefore(nextClassEnd(c.startsAt!, c.minutes)))
            .fold<LiveClass?>(null, (a, c) => a == null || c.startsAt!.isBefore(a.startsAt!) ? c : a)
        : null;
    if (papers == 0 && next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: WorkspaceCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            if (papers > 0)
              _Action(
                icon: Icons.rate_review_outlined,
                title: '$papers ${papers == 1 ? 'paper' : 'papers'} to mark',
                subtitle: 'Students are waiting for their marks',
                onTap: () async {
                  await pushWorkspace(context, const MarkingSummaryScreen());
                  ref.invalidate(markingSummaryProvider);
                },
              ),
            if (next != null)
              _Action(
                icon: Icons.videocam_outlined,
                title: next.title,
                subtitle: 'Next class · ${nextClassCountdown(next.startsAt!, next.minutes, now)}',
                onTap: () => ref.read(creatorTabProvider.notifier).state = 2,
              ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
    leading: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EFFB),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: workspaceBlue, size: 21),
    ),
    title: Text(
      title,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    subtitle: Text(
      subtitle,
      style: const TextStyle(
        fontSize: 12,
        color: Color(0xFF686978),
        height: 1.5,
      ),
    ),
    trailing: const Icon(
      Icons.chevron_right_rounded,
      color: Color(0xFF878896),
      size: 18,
    ),
    onTap: onTap,
  );
}
