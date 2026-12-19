import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/ai_questions_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _brand = Color(0xFF4F46E5);
const _green = Color(0xFF16A34A);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _red = Color(0xFFDC2626);

/// Generate questions with AI, then approve or reject each draft. Pops true when any were approved.
class AiQuestionsScreen extends ConsumerStatefulWidget {
  const AiQuestionsScreen({super.key, required this.quizId});

  final int quizId;

  @override
  ConsumerState<AiQuestionsScreen> createState() => _AiQuestionsScreenState();
}

class _AiQuestionsScreenState extends ConsumerState<AiQuestionsScreen> {
  final _source = TextEditingController();
  bool _topic = true;
  int _count = 10;

  /// The progress line while a job runs; null when none is running.
  String? _running;
  List<AiDraft>? _drafts;
  String? _error;
  final Set<int> _busy = {};
  bool _approved = false;

  AiQuestionsApi get _api => ref.read(aiQuestionsApiProvider);

  @override
  void initState() {
    super.initState();
    _loadDrafts();
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _loadDrafts() async {
    try {
      final d = await _api.pending(widget.quizId);
      if (mounted) setState(() => _drafts = d);
    } on DioException catch (e) {
      if (mounted) setState(() => _error = apiMessage(e));
    }
  }

  Future<void> _generate() async {
    final source = _source.text.trim();
    if (source.isEmpty) {
      _say(_topic ? 'Write the topic first.' : 'Paste the text first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _running = 'Starting…';
      _error = null;
    });
    try {
      final jobId = await _api.start(widget.quizId, aiJobBody(topic: _topic, source: source, count: _count));
      // As the website: check every few seconds, for up to 10 minutes.
      final until = DateTime.now().add(const Duration(minutes: 10));
      AiJob? job;
      do {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        try {
          job = await _api.job(widget.quizId, jobId);
        } on DioException catch (e) {
          // The job runs on the server either way: a dropped connection or a server hiccup is
          // checked again next time; a refusal (no access, no such job) ends the wait.
          final code = e.response?.statusCode;
          if (code != null && code < 500) rethrow;
          continue;
        }
        if (!mounted) return;
        final made = job.made;
        setState(() => _running = made != null && made > 0
            ? 'Writing questions… $made of $_count done'
            : 'Writing questions… this can take a minute.');
      } while (!(job?.done ?? false) && DateTime.now().isBefore(until));

      if (job?.status == 'failed') {
        _error = job?.error ?? 'The AI could not write questions this time. Try again.';
      } else if (!(job?.done ?? false)) {
        _error = 'Still working. Come back to this screen in a little while to review them.';
      } else {
        _source.clear();
      }
    } on DioException catch (e) {
      // e.g. no AI credits left: the server says so.
      _error = apiMessage(e);
    }
    if (!mounted) return;
    setState(() => _running = null);
    await _loadDrafts();
  }

  /// As the website: rejecting is final, so it asks first and takes an optional reason.
  Future<String?> _askReject() {
    final reason = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this question?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('It is removed for good and can\'t be added later.'),
          const SizedBox(height: 12),
          TextField(
            controller: reason,
            decoration: const InputDecoration(hintText: 'Reason (optional)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Keep')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: _red),
            onPressed: () => Navigator.of(ctx).pop(reason.text),
            child: const Text('Reject'),
          ),
        ],
      ),
    ).whenComplete(reason.dispose);
  }

  Future<void> _decide(AiDraft d, {required bool approve}) async {
    String? reason;
    if (!approve) {
      reason = await _askReject();
      if (reason == null || !mounted) return;
    }
    setState(() => _busy.add(d.id));
    try {
      approve ? await _api.approve(widget.quizId, d.id) : await _api.reject(widget.quizId, d.id, reason);
      if (!mounted) return;
      setState(() {
        _approved |= approve;
        _drafts?.remove(d);
      });
    } on DioException catch (e) {
      if (mounted) _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _busy.remove(d.id));
    }
  }

  Future<void> _approveAll() async {
    final drafts = [...?_drafts];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add all ${drafts.length} questions to the quiz?'),
        content: const Text('This includes any made earlier on the website. You can still edit or remove them in the quiz.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text('Add ${drafts.length}')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.addAll(drafts.map((d) => d.id)));
    try {
      final n = await _api.approveAll(widget.quizId, [for (final d in drafts) d.id]);
      if (!mounted) return;
      _approved |= n > 0;
      _say('$n question(s) added to the quiz.');
    } on DioException catch (e) {
      if (mounted) _say(apiMessage(e));
    }
    if (!mounted) return;
    setState(_busy.clear);
    await _loadDrafts();
  }

  @override
  Widget build(BuildContext context) {
    final drafts = _drafts;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_running != null) {
          // The job carries on on the server; say where its questions will be.
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('The AI is still writing. Open "Questions with AI" again later to review them.'),
          ));
        }
        Navigator.of(context).pop(_approved);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF9FAFB),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text('Questions with AI'),
        ),
        body: RefreshIndicator(
          onRefresh: _loadDrafts,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('From a topic')),
                  ButtonSegment(value: false, label: Text('From my text')),
                ],
                selected: {_topic},
                onSelectionChanged: _running != null ? null : (s) => setState(() => _topic = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _source,
                enabled: _running == null,
                minLines: _topic ? 2 : 6,
                maxLines: _topic ? 3 : 12,
                maxLength: maxAiSourceChars,
                decoration: InputDecoration(
                  counterText: _topic ? '' : null, // the count only matters for pasted text
                  hintText: _topic
                      ? 'e.g. Photosynthesis — light and dark reactions, Class 11'
                      : 'Paste a passage, your notes or a chapter section',
                  border: const OutlineInputBorder(),
                ),
              ),
              const Text('How many questions?', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, children: [
                for (final n in const [5, 10, 15, 20])
                  ChoiceChip(
                    label: Text('$n'),
                    selected: _count == n,
                    onSelected: _running != null ? null : (_) => setState(() => _count = n),
                  ),
              ]),
              const SizedBox(height: 6),
              const Text('Multiple-choice questions. Each run uses AI credits. Nothing goes into the quiz until you approve it.',
                  style: TextStyle(fontSize: 12.5, color: _muted)),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
                onPressed: _running != null ? null : _generate,
                icon: _running != null
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.auto_awesome_rounded),
                label: Text(_running ?? 'Write questions'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_error!, style: const TextStyle(color: _red)),
                ),
              const SizedBox(height: 24),
              Row(children: [
                Expanded(
                  child: Text(
                    drafts == null ? 'Waiting for your review' : 'Waiting for your review (${drafts.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink),
                  ),
                ),
                if (drafts != null && drafts.length > 1)
                  TextButton(
                    onPressed: _busy.isNotEmpty ? null : _approveAll,
                    child: const Text('Approve all'),
                  ),
              ]),
              const SizedBox(height: 6),
              if (drafts == null)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (drafts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('No questions waiting. Write some above.',
                      textAlign: TextAlign.center, style: TextStyle(color: _muted)),
                )
              else
                for (final (i, d) in drafts.indexed) _card(i, d),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(int i, AiDraft d) {
    final busy = _busy.contains(d.id);
    return Card(
      key: ValueKey(d.id),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            [
              'Q${i + 1}',
              if (d.written) 'Written answer',
              if (d.difficulty.isNotEmpty) '${d.difficulty[0].toUpperCase()}${d.difficulty.substring(1)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: _muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          ExamRichText(d.text, style: const TextStyle(fontSize: 15, color: _ink, height: 1.4)),
          const SizedBox(height: 8),
          if (!d.written)
            for (final (j, o) in d.options.indexed)
              if (o.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(
                      j == d.correct ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: j == d.correct ? _green : _muted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ExamRichText(
                        '${String.fromCharCode(65 + j)}. $o',
                        style: TextStyle(
                          fontSize: 14,
                          color: _ink,
                          fontWeight: j == d.correct ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ]),
                ),
          if (d.explanation?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: 4),
            ExamRichText(
              '${d.written ? 'Model answer' : 'Why'}: ${d.explanation!.trim()}',
              style: const TextStyle(fontSize: 13, color: _muted, height: 1.4),
            ),
          ],
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: _red),
              onPressed: busy ? null : () => _decide(d, approve: false),
              child: const Text('Reject'),
            ),
            const SizedBox(width: 4),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green),
              onPressed: busy ? null : () => _decide(d, approve: true),
              child: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Add to quiz'),
            ),
          ]),
        ]),
      ),
    );
  }
}
