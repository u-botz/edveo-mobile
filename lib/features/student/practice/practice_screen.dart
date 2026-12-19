import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/workspace_widgets.dart';
import 'practice_data.dart';
import 'practice_session_screen.dart';

/// A chapter counts as weak from this many answers, below this share right.
const _weakAfter = 5;
const _weakBelow = 60;

/// Question practice: the student's exam, its subjects, and each chapter with how far they've got.
/// Above the list: previous-year questions only, one difficulty, and the chapters where the
/// student gets the most wrong.
class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key});

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  /// Null: all exams.
  int? _examId;
  bool _pastPapers = false;
  String? _difficulty;

  PracticeFilter get _filter => PracticeFilter(pastPapers: _pastPapers, difficulty: _difficulty);

  Future<void> _open(PracticeChapter chapter, {bool mistakes = false, bool saved = false, PracticeTopic? at}) async {
    PracticeTopic? topic = at;
    // A chapter with topics: whole chapter or one topic.
    if (at == null && !mistakes && !saved && chapter.topics.isNotEmpty) {
      final picked = await _pickTopic(chapter);
      if (picked == null || !mounted) return;
      topic = picked.topic;
    }
    final redoMistakes = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PracticeSessionScreen(
          chapter: chapter,
          mistakes: mistakes,
          saved: saved,
          topic: topic,
          filter: mistakes || saved ? const PracticeFilter() : _filter,
        ),
      ),
    );
    if (!mounted) return;
    ref
      ..invalidate(practiceExamsProvider) // fresh progress on return
      ..invalidate(practiceGoalProvider);
    if (redoMistakes == true) await _open(chapter, mistakes: true);
  }

  /// Null: dismissed. A null topic inside: the whole chapter.
  Future<({PracticeTopic? topic})?> _pickTopic(PracticeChapter chapter) =>
      showModalBottomSheet<({PracticeTopic? topic})>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(chapter.name, style: practiceTitle),
                ),
                // Counts are of all questions; with a filter on they'd promise questions that may not match.
                if (_filter.any)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('Showing only ${_filter.describe} questions.', style: practiceSmall),
                  ),
                ListTile(
                  leading: const Icon(Icons.all_inclusive_rounded),
                  title: const Text('Whole chapter'),
                  trailing: _filter.any ? null : Text('${chapter.progress.questions}', style: practiceSmall),
                  onTap: () => Navigator.pop(sheet, (topic: null)),
                ),
                const Divider(height: 1),
                for (final t in chapter.topics)
                  ListTile(
                    title: Text(t.name),
                    trailing: _filter.any ? null : Text('${t.questions}', style: practiceSmall),
                    onTap: () => Navigator.pop(sheet, (topic: t)),
                  ),
              ],
            ),
          ),
        ),
      );

  Future<void> _refresh() async {
    ref.invalidate(practiceGoalProvider);
    ref.invalidate(practiceExamsProvider);
    // A failure shows on the page itself.
    await ref.read(practiceExamsProvider.future).then((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workspaceBackground,
    appBar: AppBar(title: const Text('Practice')),
    body: WorkspaceState<List<PracticeExam>>(
      value: ref.watch(practiceExamsProvider),
      onRetry: _refresh,
      builder: _list,
    ),
  );

  Widget _list(List<PracticeExam> exams) {
    if (exams.isEmpty) {
      return const WorkspaceEmpty(
        icon: Icons.menu_book_outlined,
        title: 'Nothing to practise yet',
        message: "Your academy hasn't added practice questions for your exam yet.",
      );
    }
    // A chosen exam that's gone after a refresh falls back to all.
    final chosen = exams.any((e) => e.id == _examId) ? _examId : null;
    final subjects = [
      for (final e in exams)
        if (chosen == null || e.id == chosen)
          for (final s in e.subjects)
            (name: chosen == null && exams.length > 1 ? '${e.name} · ${s.name}' : s.name, chapters: s.chapters),
    ];
    final chapters = [for (final s in subjects) ...s.chapters];
    final weak =
        chapters
            .where((c) => c.progress.answered >= _weakAfter && (c.progress.accuracy ?? 100) < _weakBelow)
            .toList()
          ..sort((a, b) => (a.progress.accuracy ?? 0).compareTo(b.progress.accuracy ?? 0));
    final weakTopicList = weakTopics([
      for (final e in exams)
        if (chosen == null || e.id == chosen) e,
    ]);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _GoalCard(),
          if (exams.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All exams'),
                    selected: chosen == null,
                    onSelected: (_) => setState(() => _examId = null),
                  ),
                  for (final e in exams)
                    ChoiceChip(
                      label: Text(e.name),
                      selected: chosen == e.id,
                      onSelected: (_) => setState(() => _examId = e.id),
                    ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              'Pick a chapter and keep going — every answer is checked at once, with the explanation.',
              style: practiceSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilterChip(
                  label: const Text('Previous-year only'),
                  selected: _pastPapers,
                  onSelected: (v) => setState(() => _pastPapers = v),
                ),
                for (final d in const ['easy', 'medium', 'hard'])
                  ChoiceChip(
                    label: Text('${d[0].toUpperCase()}${d.substring(1)}'),
                    selected: _difficulty == d,
                    // Tapping the chosen level again goes back to any difficulty.
                    onSelected: (_) => setState(() => _difficulty = _difficulty == d ? null : d),
                  ),
              ],
            ),
          ),
          if (chapters.any((c) => c.saved > 0)) ...[
            const _Header('Saved to study'),
            for (final c in chapters.where((c) => c.saved > 0))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const Icon(Icons.bookmark_rounded, color: workspaceBlue),
                title: Text(c.name, style: practiceBold),
                trailing: Text('${c.saved} saved', style: practiceSmall),
                onTap: () => _open(c, saved: true),
              ),
          ],
          if (weakTopicList.isNotEmpty) ...[
            const _Header('Practise my weak topics'),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Picked from your own test and practice answers, weakest first.',
                style: practiceSmall,
              ),
            ),
            for (final w in weakTopicList.take(5))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Icon(
                  Icons.flag_rounded,
                  color: w.topic.mastery == 'weak' ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                ),
                title: Text(w.topic.name, style: practiceBold),
                subtitle: Text('${w.subject} · ${w.chapter.name}', style: practiceSmall),
                trailing: Text(
                  w.topic.correctPct == null ? '' : '${w.topic.correctPct!.round()}% right',
                  style: practiceSmall,
                ),
                onTap: () => _open(w.chapter, at: w.topic),
              ),
          ],
          if (weak.isNotEmpty) ...[
            const _Header('Weak chapters'),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'You get these wrong most often. A little practice here moves your score most.',
                style: practiceSmall,
              ),
            ),
            for (final c in weak.take(3)) _ChapterTile(chapter: c, onOpen: _open, weak: true),
          ],
          for (final s in subjects) ...[
            _Header(s.name),
            for (final c in s.chapters) _ChapterTile(chapter: c, onOpen: _open),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
    child: Text(text, style: practiceTitle),
  );
}

/// Today's questions against the daily goal, the streak, and the last seven days. Hidden until the
/// goal loads, and if it can't.
class _GoalCard extends ConsumerWidget {
  const _GoalCard();

  Future<void> _change(BuildContext context, WidgetRef ref, PracticeGoal goal) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Daily goal', style: practiceTitle),
              const SizedBox(height: 4),
              const Text('Questions to answer each day. Meet it every day to build your streak.', style: practiceSmall),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in {...practiceGoalChoices, goal.target}.toList()..sort())
                    ChoiceChip(
                      label: Text('$n a day'),
                      selected: n == goal.target,
                      onSelected: (_) => Navigator.pop(sheet, n),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == goal.target) return;
    try {
      await ref.read(practiceApiProvider).setGoal(picked);
      ref.invalidate(practiceGoalProvider);
    } catch (e) {
      if (context.mounted) showWorkspaceError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(practiceGoalProvider).valueOrNull;
    if (goal == null) return const SizedBox.shrink();
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 64,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: goal.todayShare,
                          strokeWidth: 6,
                          color: goal.metToday ? practiceGreen : workspaceBlue,
                          backgroundColor: workspaceBlue.withValues(alpha: .12),
                        ),
                      ),
                      // Shrinks to stay inside the ring with large phone text.
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: FittedBox(child: Text('${goal.answeredToday}/${goal.target}', style: practiceBold)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(goal.streak > 0 ? '${goal.streak}-day streak' : 'No streak yet', style: practiceBold),
                      const SizedBox(height: 4),
                      Text(
                        goal.metToday
                            ? "Today's goal done. Come back tomorrow to keep it going."
                            : '${goal.left} more question${goal.left == 1 ? '' : 's'} to reach today\'s goal${goal.streak > 0 ? ' and keep your streak' : ''}.',
                        style: practiceSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (goal.week.length == 7) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in goal.week)
                    Semantics(
                      label: '${d.answered} answered${d.met ? ', goal met' : ''}',
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: d.met
                                ? practiceGreen
                                : workspaceBlue.withValues(alpha: d.answered > 0 ? .2 : .05),
                            child: d.met ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                          ),
                          const SizedBox(height: 4),
                          Text(days[d.date.weekday - 1], style: practiceSmall),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _change(context, ref, goal),
                child: Text('Goal: ${goal.target} a day · Change'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({required this.chapter, required this.onOpen, this.weak = false});

  final PracticeChapter chapter;
  final Future<void> Function(PracticeChapter chapter, {bool mistakes, bool saved}) onOpen;
  final bool weak;

  @override
  Widget build(BuildContext context) {
    final p = chapter.progress;
    final topics = chapter.topics.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: WorkspaceCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: () => onOpen(chapter),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(chapter.name, style: practiceBold)),
                    const Icon(Icons.chevron_right_rounded, color: practiceGrey),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: p.covered,
                    minHeight: 6,
                    color: weak ? practiceAmber : workspaceBlue,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    p.answered == 0 ? '${p.questions} questions' : '${p.answered} of ${p.questions} tried · ${p.accuracy}% right',
                    if (topics > 0) '$topics topic${topics == 1 ? '' : 's'}',
                  ].join(' · '),
                  style: practiceSmall,
                ),
                if (p.mistakes > 0 || chapter.saved > 0)
                  Wrap(
                    spacing: 4,
                    children: [
                      if (p.mistakes > 0)
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: practiceRed),
                          onPressed: () => onOpen(chapter, mistakes: true),
                          icon: const Icon(Icons.replay_rounded, size: 16),
                          label: Text('Redo ${p.mistakes} mistake${p.mistakes == 1 ? '' : 's'}'),
                        ),
                      if (chapter.saved > 0)
                        TextButton.icon(
                          onPressed: () => onOpen(chapter, saved: true),
                          icon: const Icon(Icons.bookmark_rounded, size: 16),
                          label: Text('${chapter.saved} saved'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
