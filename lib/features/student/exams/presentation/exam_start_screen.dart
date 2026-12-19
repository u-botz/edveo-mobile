import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

const _accent = Color(0xFF6154D9);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);

/// What the exam is, and Start (or Continue, when an attempt is still open).
class ExamStartScreen extends ConsumerStatefulWidget {
  const ExamStartScreen({super.key, required this.quizId});

  final int quizId;

  @override
  ConsumerState<ExamStartScreen> createState() => _ExamStartScreenState();
}

class _ExamStartScreenState extends ConsumerState<ExamStartScreen> {
  int? _openAttempt;
  bool _busy = true; // the open-attempt check below

  /// Start stays off until this is known: starting blind makes a second attempt (the server's
  /// start never resumes), leaving the open one's timer running and using up a try.
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _checkOpen();
  }

  Future<void> _checkOpen() async {
    try {
      final id = await ref.read(examsApiProvider).openAttempt(widget.quizId);
      if (mounted) {
        setState(() {
          _openAttempt = id;
          _checked = true;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin() async {
    setState(() => _busy = true);
    if (!_checked) return _checkOpen();
    try {
      final id = _openAttempt ?? await ref.read(examsApiProvider).start(widget.quizId);
      if (mounted) context.pushReplacement('/student/exams/${widget.quizId}/attempt/$id');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(examProvider(widget.quizId));
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: const Text('Exam')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _accent)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(
                  onPressed: () => ref.invalidate(examProvider(widget.quizId)), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (data) {
          final (exam, clock) = data;
          final when = DateFormat('d MMM, h:mm a');
          final String? blocked = exam.upcoming(clock)
                  ? 'Opens ${when.format(exam.opensAt!.toLocal())}.'
                  : exam.closed(clock)
                      ? 'This exam closed on ${when.format(exam.closesAt!.toLocal())}.'
                      : null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (exam.courseTitle != null)
                Text(exam.courseTitle!.toUpperCase(),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _accent, letterSpacing: 0.6)),
              const SizedBox(height: 6),
              Text(exam.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _ink)),
              const SizedBox(height: 18),
              Wrap(spacing: 10, runSpacing: 10, children: [
                _Fact(Icons.help_outline_rounded, '${exam.questionCount} questions'),
                _Fact(Icons.star_outline_rounded, '${_n(exam.totalMarks)} marks'),
                _Fact(Icons.timer_outlined,
                    (exam.minutes ?? 0) > 0 ? '${exam.minutes} min' : 'No time limit'),
                if (exam.passMarks != null) _Fact(Icons.flag_outlined, 'Pass: ${_n(exam.passMarks!)}'),
                if ((exam.negativeMarking ?? 0) > 0)
                  _Fact(Icons.remove_circle_outline_rounded, '−${_n(exam.negativeMarking!)} per wrong answer'),
                if (exam.maxAttempts != null && exam.maxAttempts! > 0)
                  _Fact(Icons.repeat_rounded, '${exam.maxAttempts} attempts allowed'),
              ]),
              if (exam.description != null && examPlainText(exam.description!).isNotEmpty) ...[
                const SizedBox(height: 20),
                ExamRichText(exam.description!, style: const TextStyle(fontSize: 14, color: _ink, height: 1.45)),
              ],
              const SizedBox(height: 20),
              if (blocked == null && (exam.answerSheet || exam.type == 'subjective')) ...[
                Text(
                  exam.answerSheet
                      ? 'Write your answers on paper, numbering each one. Then photograph every page '
                          '(or add a PDF) and upload them in order before you submit.'
                          '${exam.uploadMinutes > 0 ? ' You get ${exam.uploadMinutes} extra minutes after the writing time to upload.' : ''}'
                      : 'Type each answer, or write it on paper and add up to 5 photos per question.',
                  style: const TextStyle(fontSize: 13, color: _ink, height: 1.45),
                ),
                const SizedBox(height: 10),
              ],
              if ((exam.minutes ?? 0) > 0 && blocked == null)
                const Text(
                  'The timer starts when you begin and keeps running if you leave. Your answers are saved as you go.',
                  style: TextStyle(fontSize: 13, color: _muted),
                ),
              const SizedBox(height: 16),
              if (blocked != null)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(12)),
                  child: Text(blocked, style: const TextStyle(color: Color(0xFF92400E), fontSize: 13.5)),
                )
              else
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: _accent, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _busy ? null : _begin,
                  child: Text(
                    _busy
                        ? (_checked ? 'Opening…' : 'Checking…')
                        : !_checked
                        ? 'Try again'
                        : (_openAttempt != null ? 'Continue exam' : 'Start exam'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: _muted),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ink)),
        ]),
      );
}
