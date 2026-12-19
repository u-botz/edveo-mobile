import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../courses/data/course_detail_data.dart' show J, apiMessage, studentDioProvider;
import '../practice/practice_data.dart';
import '../practice/practice_session_screen.dart';

// The plan the teacher assigned (`module.study_plan`). Its topics are picked on the server from the
// student's own topic mastery; the student ticks tasks off here, and test tasks tick themselves.
const _base = '/api/tenant/student/study-plan';

bool canSeeStudyPlan(WidgetRef ref) => ref.watch(currentMeProvider)?.hasModule('module.study_plan') ?? false;

bool _canPractise(WidgetRef ref) =>
    ref.watch(currentMeProvider)?.hasModule('feature.quiz.chapter_practice') ?? false;

class StudyPlanTask {
  StudyPlanTask(Map<String, dynamic> j)
      : id = J.integer(j['id']),
        text = J.str(j['task_text']),
        type = J.str(j['task_type'], 'manual'),
        done = J.boolean(j['is_done']);
  final int id;
  final String text;
  final String type;
  final bool done;
}

class StudyPlanDay {
  StudyPlanDay(Map<String, dynamic> j)
      : number = J.integer(j['day_number']),
        focus = J.str(j['focus_title']),
        minutes = J.integer(j['estimated_minutes']),
        tasks = J.list(j['tasks']).map(StudyPlanTask.new).toList();
  final int number;
  final String focus;
  final int minutes;
  final List<StudyPlanTask> tasks;
}

class StudyPlanTopic {
  StudyPlanTopic(Map<String, dynamic> j)
      : topicId = J.integer(j['topic_id']),
        chapterId = J.integer(j['chapter_id']),
        name = J.str(j['topic_name'], 'Topic'),
        where = [J.strOrNull(j['subject_name']), J.strOrNull(j['chapter_name'])].whereType<String>().join(' · '),
        level = J.str(j['mastery_level']),
        reason = J.str(j['reason']);
  final int topicId;
  final int chapterId;
  final String name;
  final String where;
  final String level;
  final String reason;
}

class StudyPlan {
  StudyPlan(Map<String, dynamic> j)
      : id = J.integer(j['id']),
        status = J.str(j['status'], 'active'),
        horizonDays = J.integer(j['horizon_days']),
        title = J.str(j['title'], 'Study plan'),
        taskCount = J.integer(j['task_count']),
        tasksDone = J.integer(j['tasks_completed']),
        currentDay = J.intOrNull(j['current_day_number']),
        pace = J.str(J.map(j['pace'])['state']),
        daysBehind = J.integer(J.map(j['pace'])['days_behind']),
        days = J.list(j['days']).map(StudyPlanDay.new).toList(),
        topics = J.list(j['selection_snapshot']).map(StudyPlanTopic.new).toList();
  final int id;

  /// draft (teacher hasn't assigned it), active, completed or discarded. Students only see active.
  final String status;
  final int horizonDays;
  final String title;
  final int taskCount;
  final int tasksDone;

  /// The first day with a task left; null when everything is done.
  final int? currentDay;
  final String pace;
  final int daysBehind;
  final List<StudyPlanDay> days;
  final List<StudyPlanTopic> topics;

  StudyPlanDay? get today => days.where((d) => d.number == currentDay).firstOrNull;
}

/// Null: no plan assigned yet.
final studyPlanProvider = FutureProvider.autoDispose<StudyPlan?>((ref) async {
  final res = await ref.read(studentDioProvider).get<Object?>(_base);
  final plan = J.map(J.map(res.data)['data'])['plan'];
  return plan is Map ? StudyPlan(plan.cast<String, dynamic>()) : null;
});

String _paceLabel(StudyPlan p) => switch (p.pace) {
      'on_track' => 'On track',
      'slipping' => '${p.daysBehind} day${p.daysBehind == 1 ? '' : 's'} behind',
      'stalled' => 'Stalled: pick up from today',
      'complete' => 'All done',
      _ => '',
    };

/// Opens practice at a plan topic, when the academy has practice questions for it.
Future<void> practiseTopic(BuildContext context, WidgetRef ref, int chapterId, int topicId) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  WeakTopic? found;
  // Nothing on this screen watches the practice list, and an unwatched autoDispose provider can be
  // dropped mid-load, leaving its future pending: hold it open while reading.
  final hold = ref.listenManual(practiceExamsProvider, (_, _) {});
  try {
    final exams = await ref.read(practiceExamsProvider.future);
    for (final e in exams) {
      for (final s in e.subjects) {
        for (final c in s.chapters.where((c) => c.id == chapterId)) {
          for (final t in c.topics.where((t) => t.id == topicId)) {
            found = (chapter: c, topic: t, subject: s.name);
          }
        }
      }
    }
  } on DioException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(apiMessage(e))));
    return;
  } finally {
    hold.close();
  }
  if (found == null) {
    messenger.showSnackBar(const SnackBar(content: Text('No practice questions for this topic yet.')));
    return;
  }
  await nav.push(MaterialPageRoute<bool>(
    builder: (_) => PracticeSessionScreen(chapter: found!.chapter, topic: found.topic),
  ));
}

class StudyPlanScreen extends ConsumerStatefulWidget {
  const StudyPlanScreen({super.key});

  @override
  ConsumerState<StudyPlanScreen> createState() => _StudyPlanScreenState();
}

class _StudyPlanScreenState extends ConsumerState<StudyPlanScreen> {
  final Set<int> _busy = {};

  Future<void> _tick(StudyPlanTask t) async {
    setState(() => _busy.add(t.id));
    try {
      final dio = ref.read(studentDioProvider);
      final path = '$_base/tasks/${t.id}';
      await (t.done ? dio.delete<Object?>(path) : dio.post<Object?>(path));
      ref.invalidate(studyPlanProvider);
      await ref.read(studyPlanProvider.future);
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
    } finally {
      if (mounted) setState(() => _busy.remove(t.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(studyPlanProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My study plan')),
      body: WorkspaceState<StudyPlan?>(
        value: plan,
        onRetry: () => ref.invalidate(studyPlanProvider),
        builder: (p) => RefreshIndicator(
          onRefresh: () => ref.refresh(studyPlanProvider.future),
          child: p == null
              ? ListView(children: [
                  const SizedBox(height: 80),
                  WorkspaceEmpty(
                    icon: Icons.route_outlined,
                    title: 'No study plan yet',
                    message: _canPractise(ref)
                        ? 'Your teacher makes one from your test results. Until then, '
                            '"Practise my weak topics" in Practice works on the same weak spots.'
                        : 'Your teacher makes one from your test results. It will show here.',
                  ),
                ])
              : _PlanView(plan: p, busy: _busy, onTick: _tick),
        ),
      ),
    );
  }
}

class _PlanView extends ConsumerWidget {
  const _PlanView({required this.plan, required this.busy, required this.onTick});

  final StudyPlan plan;
  final Set<int> busy;
  final ValueChanged<StudyPlanTask> onTick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = plan;
    final share = p.taskCount == 0 ? 0.0 : p.tasksDone / p.taskCount;
    final pace = _paceLabel(p);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        Text(p.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: workspaceInk)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: share, minHeight: 8, color: workspaceBlue, backgroundColor: const Color(0xFFF1EFFB)),
        ),
        const SizedBox(height: 6),
        Text(
          '${p.tasksDone} of ${p.taskCount} tasks done${pace.isEmpty ? '' : ' · $pace'}',
          style: practiceSmall,
        ),
        if (p.topics.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Text('Why these topics', style: practiceTitle),
          const SizedBox(height: 4),
          const Text('Picked from your own answers, so your time goes where it helps most.', style: practiceSmall),
          for (final t in p.topics)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.flag_rounded,
                  color: t.level == 'weak' ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
              title: Text(t.name, style: practiceBold),
              subtitle: Text([t.where, t.reason].where((s) => s.isNotEmpty).join('\n'), style: practiceSmall),
              isThreeLine: t.reason.isNotEmpty && t.where.isNotEmpty,
              trailing: _canPractise(ref)
                  ? TextButton(
                      onPressed: () => practiseTopic(context, ref, t.chapterId, t.topicId),
                      child: const Text('Practise'),
                    )
                  : null,
            ),
        ],
        const SizedBox(height: 14),
        for (final d in p.days)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(top: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: d.number == p.currentDay ? workspaceBlue : const Color(0xFFE5E7EB)),
            ),
            child: ExpansionTile(
              initiallyExpanded: d.number == p.currentDay,
              shape: const Border(),
              title: Text('Day ${d.number}${d.number == p.currentDay ? ' · today' : ''}', style: practiceBold),
              subtitle: Text(
                [d.focus, if (d.minutes > 0) '${d.minutes} min'].where((s) => s.isNotEmpty).join(' · '),
                style: practiceSmall,
              ),
              children: [
                for (final t in d.tasks)
                  CheckboxListTile(
                    value: t.done,
                    activeColor: workspaceBlue,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: busy.contains(t.id) ? null : (_) => onTick(t),
                    title: Text(t.text, style: const TextStyle(fontSize: 14)),
                    subtitle: t.type == 'quiz' ? const Text('Ticks itself when you submit the test.', style: practiceSmall) : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Home: today's part of the plan. Hidden without the module or a plan.
class StudyPlanTodayCard extends ConsumerWidget {
  const StudyPlanTodayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canSeeStudyPlan(ref)) return const SizedBox.shrink();
    final p = ref.watch(studyPlanProvider).valueOrNull;
    // A finished plan stays "active" until the teacher closes it: Home stops nagging once it's done.
    final today = p?.today;
    if (p == null || today == null) return const SizedBox.shrink();
    final left = today.tasks.where((t) => !t.done).length;
    return Card(
      elevation: 0,
      color: const Color(0xFFF1EFFB),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: const Icon(Icons.route_outlined, color: workspaceBlue),
        title: Text('Study plan · Day ${today.number}', style: practiceBold),
        subtitle: Text(
          '${today.focus.isEmpty ? p.title : today.focus} · $left task${left == 1 ? '' : 's'} left',
          style: practiceSmall,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StudyPlanScreen())),
      ),
    );
  }
}
