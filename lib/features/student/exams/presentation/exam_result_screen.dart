import 'package:dio/dio.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/data/exam_analysis.dart';
import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _green = Color(0xFF16A34A); // means correct / passed only
const _accent = Color(0xFF6154D9);
const _accentWash = Color(0xFFF1EFFB);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _red = Color(0xFFDC2626);

String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);

String _time(Duration d) => d.inHours > 0
    ? '${d.inHours}h ${d.inMinutes.remainder(60)}m'
    : '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';

/// Score, counts and a question-by-question review with the right answers.
class ExamResultScreen extends ConsumerWidget {
  const ExamResultScreen({super.key, required this.quizId, required this.resultId});

  final int quizId;
  final int resultId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (quizId: quizId, resultId: resultId);
    final result = ref.watch(examResultProvider(key));
    final exam = ref.watch(examProvider(quizId)).valueOrNull?.$1;
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(exam?.title ?? 'Result', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: result.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _accent)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => ref.invalidate(examResultProvider(key)), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (r) => RefreshIndicator(
          color: _accent,
          onRefresh: () => ref.refresh(examResultProvider(key).future).then((_) {}, onError: (_) {}),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: [
              _Summary(result: r, totalMarks: exam?.totalMarks),
              if (r.awaitingGrading)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    'Your teacher is still marking some answers. Pull down to refresh later for the final score.',
                    style: TextStyle(fontSize: 13, color: _muted),
                  ),
                ),
              if (exam != null &&
                  exam.practice &&
                  !r.awaitingGrading &&
                  r.wrongCount > 0 &&
                  ref.watch(currentMeProvider)?.hasModule('feature.quiz.retry_wrong') != false)
                _RetryWrong(quizId: quizId, resultId: resultId, wrong: r.wrongCount),
              if (!r.awaitingGrading) _Analysis(analyse(r.responses)),
              _RankList(quizId: quizId, me: r.userId),
              if (r.responses.any((x) => x.question != null)) ...[
                const SizedBox(height: 22),
                const Text('Review', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
                const SizedBox(height: 10),
                for (final (i, resp) in r.responses.indexed)
                  if (resp.question != null) _ReviewCard(index: i, response: resp),
              ],
              const SizedBox(height: 16),
              OutlinedButton(onPressed: () => context.pop(), child: const Text('Back to exams')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the marks went: each subject, opening into its chapters, worst first.
class _Analysis extends StatelessWidget {
  const _Analysis(this.subjects);

  final List<Tally> subjects;

  static String _line1(Tally t) => '${t.right} right · ${t.wrong} wrong · ${t.skipped} skipped';

  static String? _line2(Tally t) => t.timed == 0 ? null : '${_time(t.time)} · ${_time(t.time ~/ t.timed)} a question';

  static Widget _lost(Tally t) => Text(
        t.lost == 0 ? 'Full marks' : '${_n(t.lost)} lost',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.lost == 0 ? _green : _red),
      );

  static Widget _sub(Tally t) => Text(
        [_line1(t), ?_line2(t)].join('\n'),
        style: const TextStyle(fontSize: 12.5, color: _muted, height: 1.4),
      );

  @override
  Widget build(BuildContext context) {
    if (subjects.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Where you lost marks', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
        const SizedBox(height: 10),
        for (final s in subjects)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: Colors.white,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _line),
            ),
            child: ExpansionTile(
              shape: const Border(),
              title: Row(children: [
                Expanded(child: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800, color: _ink))),
                _lost(s),
              ]),
              subtitle: _sub(s),
              children: [
                for (final c in s.chapters)
                  ListTile(
                    title: Row(children: [
                      Expanded(child: Text(c.name, style: const TextStyle(fontSize: 14, color: _ink))),
                      _lost(c),
                    ]),
                    subtitle: _sub(c),
                  ),
              ],
            ),
          ),
      ]),
    );
  }
}

/// Starts a new attempt holding only the questions answered wrong, and opens it in place of this result.
class _RetryWrong extends ConsumerStatefulWidget {
  const _RetryWrong({required this.quizId, required this.resultId, required this.wrong});

  final int quizId;
  final int resultId;
  final int wrong;

  @override
  ConsumerState<_RetryWrong> createState() => _RetryWrongState();
}

class _RetryWrongState extends ConsumerState<_RetryWrong> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    try {
      final id = await ref.read(examsApiProvider).retryWrong(widget.quizId, widget.resultId);
      if (mounted) context.pushReplacement('/student/exams/${widget.quizId}/attempt/$id');
    } on DioException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: _red, side: const BorderSide(color: _red)),
          onPressed: _busy ? null : _retry,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.replay_rounded),
          label: Text('Retry wrong questions (${widget.wrong})'),
        ),
      );
}

/// The exam's rank list (top 10) and where the student stands. Hidden when the institute doesn't
/// have the leaderboard module, or nobody has a score yet.
class _RankList extends ConsumerWidget {
  const _RankList({required this.quizId, required this.me});

  final int quizId;
  final int me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(leaderboardProvider(quizId)).valueOrNull ?? const <LeaderRow>[];
    if (board.isEmpty) return const SizedBox.shrink();
    final myRank = board.indexWhere((b) => b.userId == me);
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Rank list', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
        if (myRank >= 0)
          Text('You are #${myRank + 1} of ${board.length}', style: const TextStyle(fontSize: 13, color: _muted)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _line),
          ),
          child: Column(children: [
            for (final (i, b) in board.take(10).indexed)
              ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: b.userId == me ? _accent : _accentWash,
                  child: Text('${i + 1}',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800, color: b.userId == me ? Colors.white : _accent)),
                ),
                title: Text(b.userId == me ? 'You' : b.name,
                    style: TextStyle(
                        fontSize: 14, color: _ink, fontWeight: b.userId == me ? FontWeight.w800 : FontWeight.w600)),
                subtitle: b.time > Duration.zero ? Text(_time(b.time)) : null,
                trailing: Text(_n(b.score), style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
              ),
            // Outside the top 10: the student's own row under the list.
            if (myRank >= 10)
              ListTile(
                dense: true,
                tileColor: _accentWash,
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: _accent,
                  child: Text('${myRank + 1}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                title: const Text('You', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                trailing: Text(_n(board[myRank].score), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.result, this.totalMarks});

  final ExamResult result;
  final double? totalMarks;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final total = totalMarks;
    final color = r.awaitingGrading ? _muted : (r.passed ? _green : _red);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
      child: Column(children: [
        Text(
          total != null && total > 0 ? '${_n(r.score)} / ${_n(total)}' : _n(r.score),
          style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: color),
        ),
        const SizedBox(height: 4),
        Text(
          r.awaitingGrading ? 'Marking in progress' : (r.passed ? 'Passed' : 'Not passed'),
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
        const SizedBox(height: 16),
        Row(children: [
          _Stat('Correct', '${r.correctCount}', _green),
          _Stat('Wrong', '${r.wrongCount}', _red),
          _Stat('Skipped', '${r.skippedCount}', _muted),
          _Stat('Time', _time(r.timeTaken), _ink),
        ]),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11.5, color: _muted)),
        ]),
      );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.index, required this.response});

  final int index;
  final ExamResponse response;

  @override
  Widget build(BuildContext context) {
    final q = response.question!;
    final mine = response.answered ? q.describe(response.answer, examPlainText) : '';
    final right = q.correctAnswer(examPlainText);
    final (icon, color) = switch (response.correct) {
      true => (Icons.check_circle_rounded, _green),
      false => (Icons.cancel_rounded, _red),
      null => (Icons.remove_circle_outline_rounded, _muted),
    };
    const small = TextStyle(fontSize: 13, color: _ink, height: 1.4);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text('Question ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
          const Spacer(),
          if (response.marks != null)
            Text('${response.marks! > 0 ? '+' : ''}${_n(response.marks!)}',
                style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ]),
        if (response.time != null)
          Text('Time spent: ${_time(response.time!)}', style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 8),
        ExamRichText(q.title, style: const TextStyle(fontSize: 14, color: _ink, height: 1.4)),
        const SizedBox(height: 10),
        Text('Your answer', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _muted)),
        ExamRichText(mine.isEmpty ? 'Not answered' : mine, style: small),
        if (right != null && response.correct != true) ...[
          const SizedBox(height: 8),
          const Text('Correct answer', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _green)),
          ExamRichText(right, style: small),
        ],
        if (q.explanation != null && examPlainText(q.explanation!).isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Explanation', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _muted)),
          ExamRichText(q.explanation!, style: small),
        ],
      ]),
    );
  }
}
