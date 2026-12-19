import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/workspace_widgets.dart';
import '../../../auth/presentation/me_providers.dart';
import '../../../student/courses/data/course_detail_data.dart' show J, apiMessage, studentDioProvider;
import '../../../student/practice/practice_session_screen.dart' show practiceBold, practiceSmall, practiceTitle;
import '../../../student/study_plan/study_plan_screen.dart' show StudyPlan, StudyPlanTask;

// A teacher's view of one student's study plan: the website's Study plan tab
// (/api/tenant/students/{id}/study-plan). The server's AI writes a draft from the student's weakest
// topics; nothing reaches the student until the teacher assigns it.

bool canManageStudyPlans(WidgetRef ref) {
  final me = ref.watch(currentMeProvider);
  return (me?.hasModule('module.study_plan') ?? false) && (me?.hasCapability('student.view') ?? false);
}

/// Writing a plan with AI is a paid add-on on top of study plans.
bool canWriteStudyPlans(WidgetRef ref) =>
    ref.watch(currentMeProvider)?.hasModule('feature.ai.study_plan_generation') ?? false;

/// The same wording the website shows when writing a plan fails.
String studyPlanFailure(Object error) {
  if (error is DioException && error.type == DioExceptionType.receiveTimeout) {
    return 'The AI is taking longer than usual and may still be writing. Pull down in a minute to see '
        'the draft before writing again: another write uses more credits.';
  }
  if (error is! DioException || error.response == null) {
    return "Couldn't reach the server. Check your internet and try again.";
  }
  final body = J.map(error.response!.data);
  final code = J.strOrNull(J.map(body['error'])['code']) ?? J.strOrNull(J.map(body['errors'])['code']);
  return switch (error.response!.statusCode) {
    402 => 'Out of AI credits. Top up to write study plans.',
    409 => 'This plan changed while you were looking at it. Pull down to refresh and try again.',
    422 when code == 'InsufficientMasteryEvidenceException' =>
      'Not enough results yet. This student needs some answered test or practice questions, '
          'and the exam syllabus needs topics, before a plan can be made.',
    429 => "This student has had this month's allowed AI plans. Try again next month.",
    503 => "The AI service didn't respond. Nothing was charged. Try again in a moment.",
    500 when code == 'ai_malformed_response' => 'The AI returned an unusable plan twice. Nothing was saved.',
    _ => apiMessage(error),
  };
}

typedef StudyPlans = ({StudyPlan? plan, String? waitingDraft, int? waitingDraftId});

/// The plan on screen, plus a newer draft (title and id) that can't be assigned while [plan] runs.
StudyPlans readPlans(Map<String, dynamic> data) {
  final current = data['current'];
  final plan = current is Map ? StudyPlan(current.cast<String, dynamic>()) : null;
  final newest = J.list(data['history']).firstOrNull;
  final waiting =
      plan?.status == 'active' &&
      newest != null &&
      J.str(newest['status']) == 'draft' &&
      J.integer(newest['id']) != plan?.id;
  return (
    plan: plan,
    waitingDraft: waiting ? J.str(newest['title'], 'New plan') : null,
    waitingDraftId: waiting ? J.integer(newest['id']) : null,
  );
}

final _planProvider = FutureProvider.autoDispose.family<StudyPlans, int>((ref, studentId) async {
  final res = await ref.read(studentDioProvider).get<Object?>('/api/tenant/students/$studentId/study-plan');
  return readPlans(J.map(J.map(res.data)['data']));
});

/// One plan in full, for a waiting draft the list above only names.
final _draftProvider = FutureProvider.autoDispose.family<StudyPlan, ({int student, int plan})>((ref, k) async {
  final res = await ref.read(studentDioProvider).get<Object?>('/api/tenant/students/${k.student}/study-plan/${k.plan}');
  return StudyPlan(J.map(J.map(res.data)['data']));
});

const _red = Color(0xFFDC2626);

class TeacherStudyPlanScreen extends ConsumerStatefulWidget {
  const TeacherStudyPlanScreen({super.key, required this.studentId, required this.name});

  final int studentId;
  final String name;

  @override
  ConsumerState<TeacherStudyPlanScreen> createState() => _TeacherStudyPlanScreenState();
}

class _TeacherStudyPlanScreenState extends ConsumerState<TeacherStudyPlanScreen> {
  int _days = 14;
  bool _busy = false;
  bool _showDraft = false; // looking at the waiting draft instead of the running plan
  String? _failure; // stays on screen until the next try, like the website

  String get _base => '/api/tenant/students/${widget.studentId}/study-plan';

  Future<void> _call(Future<void> Function(Dio dio) call, {String? done, bool writing = false}) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    // Only the action decides success: a reload that fails afterwards must not read as a failed
    // (and, for an AI write, paid) action.
    try {
      await call(ref.read(studentDioProvider));
      if (done != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on DioException catch (e) {
      if (mounted) setState(() => _failure = writing ? studyPlanFailure(e) : apiMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    // Reloaded either way: a write that timed out here may still have finished on the server.
    ref.invalidate(_planProvider(widget.studentId));
    ref.invalidate(_draftProvider);
  }

  Future<void> _write({required bool replacing}) async {
    if (replacing) {
      final ok = await _confirm(
        'Write a new plan?',
        'The AI writes a fresh draft from ${widget.name}\'s latest results. It uses AI credits. '
            'The current plan stays as it is; the new draft waits for you to check and assign it.',
        'Write plan',
      );
      if (!ok) return;
    }
    await _call(
      // The AI can take over a minute (it retries a bad answer once): far past the app's usual 30 s.
      (dio) => dio.post<Object?>(
        _base,
        data: {'horizon_days': _days},
        options: Options(receiveTimeout: const Duration(minutes: 3)),
      ),
      done: 'Draft ready. Check it, then assign it.',
      writing: true,
    );
  }

  Future<bool> _confirm(String title, String body, String action, {bool danger = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: _red) : null,
              onPressed: () => Navigator.pop(d, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _close(StudyPlan p, String outcome) async {
    final discard = outcome == 'discarded';
    final ok = await _confirm(
      discard ? 'Discard this plan?' : 'Mark this plan complete?',
      discard
          ? '${widget.name} stops seeing it. It stays in the plan history.'
          : 'It ends for ${widget.name} and stays in the plan history.',
      discard ? 'Discard' : 'Mark complete',
      danger: discard,
    );
    if (ok) {
      await _call(
        (dio) => dio.patch<Object?>('$_base/${p.id}', data: {'outcome': outcome}),
        done: discard ? 'Plan discarded.' : 'Plan marked complete.',
      );
      if (mounted && p.status == 'draft') setState(() => _showDraft = false);
    }
  }

  Widget _lengthPicker() => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text('Plan length', style: practiceSmall),
      // The server takes 3–30 days; the website offers these four.
      for (final d in const [7, 14, 21, 30])
        ChoiceChip(
          label: Text('$d days'),
          selected: _days == d,
          onSelected: _busy ? null : (_) => setState(() => _days = d),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(_planProvider(widget.studentId));
    final canWrite = canWriteStudyPlans(ref);
    return Scaffold(
      appBar: AppBar(title: Text('Study plan · ${widget.name}')),
      body: WorkspaceState<StudyPlans>(
        value: plan,
        onRetry: () => ref.invalidate(_planProvider(widget.studentId)),
        builder: (plans) {
          final p = plans.plan;
          return RefreshIndicator(
            onRefresh: () => ref.refresh(_planProvider(widget.studentId).future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              children: [
                if (_failure != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
                    child: Text(_failure!, style: const TextStyle(color: Color(0xFF991B1B), height: 1.4)),
                  ),
                if (_busy) const LinearProgressIndicator(color: workspaceBlue),
                if (plans.waitingDraftId != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
                    decoration: BoxDecoration(color: const Color(0xFFF1EFFB), borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _showDraft
                              ? 'You are looking at the new draft. ${widget.name} still follows the current plan. '
                                    'To assign this draft, end the current plan first.'
                              : 'A new draft is ready: "${plans.waitingDraft}". Check it here; to assign it, end '
                                    'this plan first.',
                          style: const TextStyle(height: 1.4, color: workspaceInk),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => setState(() => _showDraft = !_showDraft),
                            child: Text(_showDraft ? 'Back to current plan' : 'View new draft'),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_showDraft && plans.waitingDraftId != null)
                  ...ref
                      .watch(_draftProvider((student: widget.studentId, plan: plans.waitingDraftId!)))
                      .when(
                        loading: () => const [Center(child: CircularProgressIndicator())],
                        error: (e, _) => [Text(apiMessage(e), style: practiceSmall)],
                        data: (d) => [
                          _Header(plan: d),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _busy ? null : () => _close(d, 'discarded'),
                            style: OutlinedButton.styleFrom(foregroundColor: _red),
                            child: const Text('Discard this draft'),
                          ),
                          _Body(plan: d, busy: true, onTick: (_) {}),
                        ],
                      )
                else ...[
                  if (p == null || p.status == 'completed' || p.status == 'discarded') ...[
                    if (p == null)
                      WorkspaceEmpty(
                        icon: Icons.route_outlined,
                        title: 'No study plan yet',
                        message: canWrite
                            ? 'Make a day-by-day plan from ${widget.name}\'s weakest topics, picked from their own '
                                  'answers. You check it before ${widget.name} sees it.'
                            : 'AI study plans are not part of your academy\'s plan yet, so plans can\'t be made here.',
                      )
                    else
                      Text('The last plan was ${p.status}. Write a new one when ready.', style: practiceSmall),
                    if (canWrite) ...[
                      const SizedBox(height: 12),
                      _lengthPicker(),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _write(replacing: false),
                        icon: const Icon(Icons.auto_awesome_rounded),
                        label: Text(_busy ? 'Writing… (up to a minute)' : 'Write a plan with AI'),
                      ),
                    ],
                  ],
                  if (p != null) ...[
                    const SizedBox(height: 8),
                    _Header(plan: p),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (p.status == 'draft')
                          FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _call(
                                    (dio) => dio.post<Object?>('$_base/${p.id}/activate'),
                                    done: 'Assigned. ${widget.name} can see it now.',
                                  ),
                            icon: const Icon(Icons.check_circle_outline_rounded),
                            label: const Text('Assign to student'),
                          ),
                        if (p.status == 'active')
                          OutlinedButton(
                            onPressed: _busy ? null : () => _close(p, 'completed'),
                            child: const Text('Mark complete'),
                          ),
                        if (p.status == 'draft' || p.status == 'active')
                          OutlinedButton(
                            onPressed: _busy ? null : () => _close(p, 'discarded'),
                            style: OutlinedButton.styleFrom(foregroundColor: _red),
                            child: const Text('Discard'),
                          ),
                        if (canWrite && (p.status == 'draft' || p.status == 'active'))
                          TextButton.icon(
                            onPressed: _busy ? null : () => _write(replacing: true),
                            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                            label: const Text('Write a new plan'),
                          ),
                      ],
                    ),
                    if (canWrite && (p.status == 'draft' || p.status == 'active')) ...[
                      const SizedBox(height: 8),
                      _lengthPicker(),
                    ],
                    _Body(
                      plan: p,
                      busy: _busy,
                      onTick: (t) => _call((dio) {
                        final path = '$_base/${p.id}/tasks/${t.id}';
                        return t.done ? dio.delete<Object?>(path) : dio.post<Object?>(path);
                      }),
                    ),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.plan});
  final StudyPlan plan;

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final (label, colour) = switch (p.status) {
      'draft' => ('Draft · not shown to the student yet', const Color(0xFFD97706)),
      'active' => ('Assigned', const Color(0xFF16A34A)),
      'completed' => ('Completed', workspaceBlue),
      _ => ('Discarded', const Color(0xFF6B7280)),
    };
    final pace = switch (p.pace) {
      'on_track' => ' · on track',
      'slipping' => ' · ${p.daysBehind} day${p.daysBehind == 1 ? '' : 's'} behind',
      'stalled' => ' · stalled',
      _ => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: colour, fontWeight: FontWeight.w800, fontSize: 12.5),
        ),
        const SizedBox(height: 4),
        Text(
          p.title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: workspaceInk),
        ),
        const SizedBox(height: 4),
        Text(
          '${p.horizonDays} days · ${p.tasksDone} of ${p.taskCount} tasks done${p.status == 'active' ? pace : ''}',
          style: practiceSmall,
        ),
        if (p.status == 'active' && p.currentDay == null && p.taskCount > 0)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Every task is done. Mark the plan complete, then write the next one from fresh results.',
              style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.plan, required this.busy, required this.onTick});
  final StudyPlan plan;
  final bool busy;
  final ValueChanged<StudyPlanTask> onTick;

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (p.topics.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text('Why these topics', style: practiceTitle),
          const SizedBox(height: 2),
          const Text('Ranked from the student\'s own answers, weakest first.', style: practiceSmall),
          for (final t in p.topics)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.flag_rounded, color: t.level == 'weak' ? _red : const Color(0xFFD97706)),
              title: Text(t.name, style: practiceBold),
              subtitle: Text([t.where, t.reason].where((s) => s.isNotEmpty).join('\n'), style: practiceSmall),
              isThreeLine: t.where.isNotEmpty && t.reason.isNotEmpty,
            ),
        ],
        const SizedBox(height: 8),
        for (final d in p.days)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(top: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: ExpansionTile(
              shape: const Border(),
              initiallyExpanded: d.number == p.currentDay || (p.status == 'draft' && d.number == 1),
              title: Text('Day ${d.number}', style: practiceBold),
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
                    // Ticking means something only on a plan the student is following.
                    onChanged: p.status != 'active' || busy ? null : (_) => onTick(t),
                    title: Text(t.text, style: const TextStyle(fontSize: 14)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
