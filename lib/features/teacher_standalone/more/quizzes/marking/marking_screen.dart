import 'dart:async';

import 'package:dio/dio.dart';
import 'package:edveo/core/links.dart';
import 'package:edveo/core/widgets/leave_guard.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/marking/marking_data.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' hide XFile;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const _brand = Color(0xFF4F46E5);
const _green = Color(0xFF16A34A);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFB45309);

String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

void _viewImage(BuildContext context, String url) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: InteractiveViewer(maxScale: 6, child: Center(child: Image.network(url))),
      ),
    ));

/// Photos or answer-sheet pages, numbered; photos open full screen to zoom, PDFs open outside.
class _Files extends StatelessWidget {
  const _Files(this.urls, {this.size = 84, this.onLongPress});

  final List<String> urls;
  final double size;
  final void Function(int index)? onLongPress;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: size,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: urls.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final url = urls[i];
            return InkWell(
              onTap: () => isPdf(url) ? openExternal(context, url) : _viewImage(context, url),
              onLongPress: onLongPress == null ? null : () => onLongPress!(i),
              child: Stack(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: isPdf(url)
                      ? Container(
                          width: size,
                          height: size,
                          color: const Color(0xFFFEE2E2),
                          child: const Icon(Icons.picture_as_pdf_rounded, color: _red),
                        )
                      : Image.network(url,
                          width: size,
                          height: size,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              Container(width: size, height: size, color: _line, child: const Icon(Icons.broken_image))),
                ),
                Positioned(
                  left: 4,
                  top: 4,
                  child: CircleAvatar(
                    radius: 11,
                    backgroundColor: Colors.black54,
                    child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
              ]),
            );
          },
        ),
      );
}

/// Downloads one student's written answers as a PDF and opens the share sheet (a PDF app, print, WhatsApp).
Future<void> _sharePdf(BuildContext context, WidgetRef ref, int quizId, int resultId, String student) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('Making the PDF…')));
  try {
    final safe = student.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
    final path = '${(await getTemporaryDirectory()).path}/${safe.isEmpty ? 'answers' : safe}-$resultId.pdf';
    await downloadAnswersPdf(ref.read(studentDioProvider), quizId, resultId, path);
    messenger.hideCurrentSnackBar();
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'application/pdf')], title: student));
  } on DioException catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
        content: Text(e.response?.statusCode == 404 ? 'No written answers to put in a PDF.' : apiMessage(e))));
  }
}

/// A student's answer-sheet pages. With [editable] (answer-sheet quizzes, while marking) the
/// teacher adds pages the student sent another way, photos or a PDF, and removes wrong ones.
class _SheetPages extends ConsumerStatefulWidget {
  const _SheetPages({super.key, required this.quizId, required this.resultId, required this.pages, required this.editable});

  final int quizId;
  final int resultId;
  final List<String> pages;
  final bool editable;

  @override
  ConsumerState<_SheetPages> createState() => _SheetPagesState();
}

class _SheetPagesState extends ConsumerState<_SheetPages> {
  late final List<String> _pages = [...widget.pages];
  int _uploading = 0;
  bool _removing = false;

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _add() async {
    final room = maxSheetPages - _pages.length;
    if (room <= 0) return _say('Only $maxSheetPages pages fit on one answer sheet.');
    final pdf = await showModalBottomSheet<bool>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photos, in page order'),
            onTap: () => Navigator.pop(s, false),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('A PDF file'),
            onTap: () => Navigator.pop(s, true),
          ),
        ]),
      ),
    );
    if (pdf == null) return;
    final files = <({String path, String name})>[];
    if (pdf) {
      final f = (await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']))
          ?.files
          .singleOrNull;
      if (f?.path == null) return;
      if (f!.size > 20 * 1024 * 1024) return _say('${f.name} is larger than 20 MB.');
      files.add((path: f.path!, name: f.name));
    } else {
      // Shrunk as on the student's phone: a 12 MP photo is slow to send.
      final picked = await ImagePicker().pickMultiImage(maxWidth: 2000, maxHeight: 2000, imageQuality: 80);
      if (picked.length > room) _say('Only $maxSheetPages pages fit on one answer sheet.');
      files.addAll([for (final p in picked.take(room)) (path: p.path, name: p.name)]);
    }
    if (!mounted) return;
    setState(() => _uploading = files.length);
    // One after another, so the pages keep their order.
    for (final f in files) {
      try {
        final path = await uploadSheetPage(ref.read(studentDioProvider), widget.quizId, widget.resultId, f.path, f.name);
        if (mounted) setState(() => _pages.add(answerFileUrl(path)));
      } on DioException catch (e) {
        _say('Could not add ${f.name}: ${apiMessage(e)}');
      } finally {
        if (mounted) setState(() => _uploading--);
      }
    }
  }

  Future<void> _remove(int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Remove page ${index + 1}?'),
        content: const Text("It comes off this student's answer sheet."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _removing = true);
    try {
      await deleteSheetPage(ref.read(studentDioProvider), widget.quizId, widget.resultId, index);
      if (mounted) setState(() => _pages.removeAt(index));
    } on DioException catch (e) {
      _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pages.isEmpty && !widget.editable) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Answer sheet · ${_pages.length} page${_pages.length == 1 ? '' : 's'}',
            style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
        const SizedBox(height: 4),
        Text(
          _pages.isEmpty
              ? 'The student has not uploaded any pages.'
              : 'Tap a page to zoom${widget.editable ? ', hold it to remove' : ''}. Every answer below is marked from these pages.',
          style: const TextStyle(fontSize: 12.5, color: _muted),
        ),
        if (_pages.isNotEmpty) ...[
          const SizedBox(height: 8),
          _Files(_pages, size: 110, onLongPress: widget.editable && !_removing ? _remove : null),
        ],
        if (widget.editable)
          TextButton.icon(
            onPressed: _uploading > 0 ? null : _add,
            icon: _uploading > 0
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_uploading > 0 ? 'Adding $_uploading…' : 'Add pages the student sent you'),
          ),
      ]),
    );
  }
}

// ── Every quiz with marking left ────────────────────────────────────────────

/// The teacher's marking list across quizzes, the longest-waiting first.
class MarkingSummaryScreen extends ConsumerWidget {
  const MarkingSummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(markingSummaryProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Mark answers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: summary.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => ref.invalidate(markingSummaryProvider), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (quizzes) => RefreshIndicator(
          onRefresh: () => ref.refresh(markingSummaryProvider.future).then((_) {}, onError: (_) {}),
          child: quizzes.isEmpty
              ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                  SizedBox(height: 120),
                  Icon(Icons.task_alt_rounded, size: 48, color: _green),
                  SizedBox(height: 12),
                  Text('Nothing left to mark',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                ])
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    for (final q in quizzes)
                      Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
                        child: ListTile(
                          title: Text(q.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([
                            '${q.papers} paper${q.papers == 1 ? '' : 's'} · ${q.answers} answer${q.answers == 1 ? '' : 's'}',
                            if (q.oldest != null) 'waiting since ${DateFormat('d MMM').format(q.oldest!)}',
                            if (q.aiQueued > 0) 'AI still marking ${q.aiQueued}',
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(
                                builder: (_) => MarkingQueueScreen(quizId: q.quizId, title: q.title),
                              ))
                              .then((_) => ref.invalidate(markingSummaryProvider)),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── Papers waiting for marks ────────────────────────────────────────────────

/// Every handed-in paper of a quiz that still has written answers to mark.
class MarkingQueueScreen extends ConsumerStatefulWidget {
  const MarkingQueueScreen({super.key, required this.quizId, required this.title});

  final int quizId;
  final String title;

  @override
  ConsumerState<MarkingQueueScreen> createState() => _MarkingQueueScreenState();
}

class _MarkingQueueScreenState extends ConsumerState<MarkingQueueScreen> {
  int get quizId => widget.quizId;
  String get title => widget.title;

  /// While the AI is still marking answers, the list is fetched again every few seconds.
  Timer? _poll;
  bool _aiRunning = false;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _watchAi(List<MarkPaper> papers) {
    final queued = papers.any((p) => p.items.any((i) => i.ai?.queued ?? false));
    if (queued && _poll == null) {
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => ref.invalidate(markingQueueProvider(quizId)));
    } else if (!queued) {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _runAi() async {
    setState(() => _aiRunning = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await runAiMarking(ref.read(studentDioProvider), quizId);
      messenger.showSnackBar(SnackBar(
          content: Text(n > 0
              ? 'Sent $n paper${n == 1 ? '' : 's'} to the AI. Suggestions appear here as they finish.'
              : 'No new typed answers with a checklist to mark.')));
      ref.invalidate(markingQueueProvider(quizId));
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiMessage(e))));
    } finally {
      if (mounted) setState(() => _aiRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(markingQueueProvider(quizId));
    final papers = queue.valueOrNull;
    if (papers != null) _watchAi(papers);
    // As the website: the add-on, and at least one waiting answer with a checklist to mark against.
    final canRunAi = (ref.watch(currentMeProvider)?.hasModule('module.erp.answer_audit') ?? false) &&
        (papers?.any((p) => p.items.any((i) => i.checklist.isNotEmpty)) ?? false);
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Mark answers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(title, style: const TextStyle(fontSize: 12, color: _muted), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
        actions: [
          if (canRunAi)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: _aiRunning ? null : _runAi,
                icon: _aiRunning
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome_rounded),
                label: const Text('AI marks'),
              ),
            ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) {
              final nav = Navigator.of(context);
              if (v == 'marked') {
                nav
                    .push(MaterialPageRoute<void>(builder: (_) => ResultsScreen(quizId: quizId, title: title)))
                    .then((_) => ref.invalidate(markingQueueProvider(quizId)));
              } else if (papers != null) {
                nav
                    .push(MaterialPageRoute<void>(
                      builder: (_) => MarkByQuestionScreen(quizId: quizId, questions: byQuestion(papers)),
                    ))
                    .then((_) => ref.invalidate(markingQueueProvider(quizId)));
              }
            },
            itemBuilder: (_) => [
              if (papers?.isNotEmpty ?? false)
                const PopupMenuItem(value: 'by_question', child: Text('Mark by question')),
              const PopupMenuItem(value: 'marked', child: Text('Results · change marks')),
            ],
          ),
        ],
      ),
      body: queue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(
                  onPressed: () => ref.invalidate(markingQueueProvider(quizId)), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (papers) => RefreshIndicator(
          onRefresh: () => ref.refresh(markingQueueProvider(quizId).future).then((_) {}, onError: (_) {}),
          child: papers.isEmpty
              ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                  SizedBox(height: 120),
                  Icon(Icons.task_alt_rounded, size: 48, color: _green),
                  SizedBox(height: 12),
                  Text('Nothing left to mark',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                  SizedBox(height: 4),
                  Text('Written answers appear here once students hand in.',
                      textAlign: TextAlign.center, style: TextStyle(color: _muted)),
                ])
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Text('${papers.length} paper${papers.length == 1 ? '' : 's'} to mark',
                        style: const TextStyle(fontSize: 12.5, color: _muted)),
                    const SizedBox(height: 8),
                    for (final (i, p) in papers.indexed)
                      Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFFEEF2FF),
                            child: Text(p.student.characters.first.toUpperCase(),
                                style: const TextStyle(color: _brand, fontWeight: FontWeight.w800)),
                          ),
                          title: Text(p.student, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([
                            '${p.items.length} answer${p.items.length == 1 ? '' : 's'} to mark',
                            if (p.sheet.isNotEmpty) '${p.sheet.length}-page answer sheet',
                            if (p.items.any((x) => x.ai?.usable ?? false)) 'AI marks ready',
                            if (p.items.any((x) => x.ai?.queued ?? false)) 'AI still marking',
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => MarkPaperScreen(quizId: quizId, papers: papers, index: i),
                          )),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── One paper ───────────────────────────────────────────────────────────────

/// One student's paper: each answer with its question, checklist and marks. When every answer is
/// saved, the next paper opens.
class MarkPaperScreen extends ConsumerStatefulWidget {
  const MarkPaperScreen({super.key, required this.quizId, required this.papers, required this.index});

  final int quizId;
  final List<MarkPaper> papers;
  final int index;

  @override
  ConsumerState<MarkPaperScreen> createState() => _MarkPaperScreenState();
}

class _MarkPaperScreenState extends ConsumerState<MarkPaperScreen> {
  final Set<int> _saved = {};
  final Set<int> _edited = {};

  MarkPaper get _paper => widget.papers[widget.index];

  void _onSaved(int responseId) {
    setState(() => _saved.add(responseId));
    if (_paper.items.every((i) => _saved.contains(i.responseId))) {
      ref.invalidate(markingQueueProvider(widget.quizId));
      final next = widget.index + 1;
      final messenger = ScaffoldMessenger.of(context);
      Timer(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        if (next < widget.papers.length) {
          messenger.showSnackBar(SnackBar(content: Text('${_paper.student}: marked. Next paper.')));
          Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
            builder: (_) => MarkPaperScreen(quizId: widget.quizId, papers: widget.papers, index: next),
          ));
        } else {
          messenger.showSnackBar(const SnackBar(content: Text('All papers marked.')));
          Navigator.of(context).pop();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _paper;
    final left = p.items.where((i) => !_saved.contains(i.responseId)).length;
    return LeaveGuard(
      dirty: () => _edited.difference(_saved).isNotEmpty,
      message: 'Marks or notes you typed on this paper are not saved yet.',
      child: Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.student, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text('Paper ${widget.index + 1} of ${widget.papers.length} · $left left',
              style: const TextStyle(fontSize: 12, color: _muted)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Answers as PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _sharePdf(context, ref, widget.quizId, p.resultId, p.student),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          _SheetPages(
            key: ValueKey(p.resultId),
            quizId: widget.quizId,
            resultId: p.resultId,
            pages: p.sheet,
            // The server takes teacher pages only on answer-sheet quizzes, as the website offers them.
            editable: J.str(ref.watch(editableQuizProvider(widget.quizId)).valueOrNull?.raw['answer_mode']) ==
                'answer_sheet',
          ),
          for (final item in p.items)
            _AnswerCard(
              key: ValueKey(item.responseId),
              quizId: widget.quizId,
              item: item,
              saved: _saved.contains(item.responseId),
              onSaved: () => _onSaved(item.responseId),
              onEdited: () => _edited.add(item.responseId),
            ),
        ],
      ),
    ));
  }
}

class _AnswerCard extends ConsumerStatefulWidget {
  const _AnswerCard({
    super.key,
    required this.quizId,
    required this.item,
    required this.saved,
    required this.onSaved,
    this.onEdited,
    this.remark = false,
    this.showStudent = false,
  });

  final int quizId;
  final MarkItem item;
  final bool saved;
  final VoidCallback onSaved;

  /// The teacher changed the marks or the note (not saved yet): Back asks first.
  final VoidCallback? onEdited;

  /// An answer already marked: starts from its marks and note, and saves as a re-mark.
  final bool remark;

  /// Marking one question across papers: the student's name heads the card, not the question.
  final bool showStudent;

  @override
  ConsumerState<_AnswerCard> createState() => _AnswerCardState();
}

class _AnswerCardState extends ConsumerState<_AnswerCard> {
  late final MarkItem _i = widget.item;

  /// Starts from the marks already given, else the AI's suggestion; saving is the teacher's confirmation.
  late final TextEditingController _marks = TextEditingController(
      text: _i.marksAwarded != null
          ? _n(_i.marksAwarded!)
          : (_i.ai?.usable ?? false ? _n(_i.ai!.total!) : ''));
  late final TextEditingController _feedback = TextEditingController(text: _i.feedback ?? '');

  /// Save all: saves this card if marks are typed in; false when it was left blank or failed.
  Future<bool> saveIfFilled() async {
    if (widget.saved || _marks.text.trim().isEmpty) return false;
    return _save();
  }

  /// Marks per checklist point, the AI's where it filled them in.
  late final List<double> _points = [
    for (var k = 0; k < _i.checklist.length; k++)
      _i.ai != null && _i.ai!.pointMarks.length == _i.checklist.length ? _i.ai!.pointMarks[k] : 0,
  ];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Fires on edits only: the text the card starts with does not count.
    _marks.addListener(_edited);
    _feedback.addListener(_edited);
  }

  void _edited() => widget.onEdited?.call();

  @override
  void dispose() {
    _marks.dispose();
    _feedback.dispose();
    super.dispose();
  }

  void _setPoint(int k, double value) {
    setState(() {
      _points[k] = value;
      final total = _points.fold<double>(0, (a, b) => a + b);
      _marks.text = _n(total > _i.maxMarks ? _i.maxMarks : total);
    });
  }

  Future<bool> _save() async {
    final value = double.tryParse(_marks.text.trim());
    if (value == null || value < 0 || value > _i.maxMarks) {
      setState(() => _error = 'Enter marks from 0 to ${_n(_i.maxMarks)}.');
      return false;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (widget.remark ? remarkAnswer : saveMarks)(
          ref.read(studentDioProvider), widget.quizId, _i.responseId, value, _feedback.text);
      if (mounted) setState(() => _saving = false);
      widget.onSaved();
      return true;
    } on DioException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.response == null ? "Couldn't save — no internet. Try again." : apiMessage(e);
        });
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _i;
    final ai = i.ai;
    const small = TextStyle(fontSize: 13, color: _ink, height: 1.4);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 250),
      opacity: widget.saved ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: widget.saved ? const Color(0xFFF0FDF4) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: widget.saved ? _green : _line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: widget.showStudent
                  ? Text(i.studentName.isEmpty ? 'Student ${i.studentId}' : i.studentName,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink))
                  : i.question.isEmpty
                      ? Text('Question ${i.questionId}', style: const TextStyle(fontWeight: FontWeight.w700))
                      : ExamRichText(i.question,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink, height: 1.4)),
            ),
            const SizedBox(width: 8),
            Text('Max ${_n(i.maxMarks)}', style: const TextStyle(fontSize: 12, color: _muted)),
          ]),
          if (!widget.showStudent && i.questionImage != null) ExamImage(i.questionImage!, maxHeight: 200),
          if (!widget.showStudent && i.questionFigure != null) QuestionFigure(i.questionFigure!),
          const SizedBox(height: 10),
          const Text('Answer', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _muted)),
          const SizedBox(height: 2),
          if (i.answer != null)
            ExamRichText(i.answer!, style: small)
          else if (i.photos.isEmpty)
            Text(i.sheet.isNotEmpty ? 'On the answer sheet above.' : 'No answer written.',
                style: const TextStyle(fontSize: 13, color: _muted)),
          if (i.photos.isNotEmpty) ...[const SizedBox(height: 6), _Files(i.photos)],
          if (ai != null) ...[const SizedBox(height: 10), _aiNote(ai)],
          if (i.checklist.isNotEmpty) ...[const SizedBox(height: 10), _checklist()],
          const SizedBox(height: 12),
          if (widget.saved)
            Row(children: [
              const Icon(Icons.check_circle_rounded, color: _green, size: 18),
              const SizedBox(width: 6),
              Text('Saved: ${_marks.text} / ${_n(i.maxMarks)}',
                  style: const TextStyle(color: _green, fontWeight: FontWeight.w700)),
            ])
          else ...[
            Row(children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _marks,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(
                    labelText: 'Marks',
                    suffixText: '/ ${_n(i.maxMarks)}',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              for (final v in {0.0, i.maxMarks})
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(v == 0 ? '0' : 'Full'),
                    onPressed: () => setState(() => _marks.text = _n(v)),
                  ),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _feedback,
              maxLength: 2000,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Note for the student (optional)',
                border: OutlineInputBorder(),
                isDense: true,
                counterText: '',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: _red, fontSize: 13)),
              ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _brand),
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving…'
                    : widget.remark
                        ? 'Change marks'
                        : (ai?.usable ?? false ? 'Confirm marks' : 'Save marks')),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _aiNote(AiSuggestion ai) {
    if (ai.queued) {
      return const Text('The AI is still marking this answer. Pull down on the list to refresh.',
          style: TextStyle(fontSize: 12.5, color: _muted));
    }
    if (!ai.usable) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('AI suggests ${_n(ai.total!)} / ${_n(_i.maxMarks)} — check before confirming',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _brand)),
        for (final f in ai.flags)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(aiFlagText[f] ?? f, style: const TextStyle(fontSize: 12, color: _amber)),
          ),
        if (ai.transcript != null) ...[
          const SizedBox(height: 6),
          const Text('What the AI read', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _muted)),
          Text(ai.transcript!, style: const TextStyle(fontSize: 12.5, color: _ink)),
        ],
      ]),
    );
  }

  /// The question's answer checklist: None / Half / Full per point fills in the marks (never
  /// above the question's maximum); the teacher can still type a different number.
  Widget _checklist() => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('ANSWER CHECKLIST',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _muted, letterSpacing: 0.4)),
          for (final (k, p) in _i.checklist.indexed) ...[
            const SizedBox(height: 8),
            ExamRichText('${p.description}  (${_n(p.marks)})', style: const TextStyle(fontSize: 13, color: _ink)),
            if (_i.ai != null && k < _i.ai!.evidence.length && _i.ai!.evidence[k] != null)
              Text('Student wrote: “${_i.ai!.evidence[k]}”',
                  style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: _muted)),
            if (p.alternatives.isNotEmpty)
              Text('Also accept: ${p.alternatives.join('; ')}', style: const TextStyle(fontSize: 12, color: _muted)),
            if (p.wrongAnswers.isNotEmpty)
              Text('No marks for: ${p.wrongAnswers.join('; ')}', style: const TextStyle(fontSize: 12, color: _red)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final (label, value) in [
                ('None', 0.0),
                if (partlyMarks(p.marks) > 0) ('Half', partlyMarks(p.marks)),
                ('Full', p.marks),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _points[k] == value,
                  onSelected: widget.saved ? null : (_) => _setPoint(k, value),
                ),
            ]),
          ],
        ]),
      );
}

// ── One question across every paper ─────────────────────────────────────────

/// Marking question by question: each question once, then every student's answer to it.
/// Save all saves each answer with marks typed in; blank ones wait.
class MarkByQuestionScreen extends ConsumerStatefulWidget {
  const MarkByQuestionScreen({super.key, required this.quizId, required this.questions, this.index = 0});

  final int quizId;

  /// The queue's answers, one list per question.
  final List<List<MarkItem>> questions;
  final int index;

  @override
  ConsumerState<MarkByQuestionScreen> createState() => _MarkByQuestionScreenState();
}

class _MarkByQuestionScreenState extends ConsumerState<MarkByQuestionScreen> {
  final Set<int> _saved = {};
  final Set<int> _edited = {};
  bool _savingAll = false;
  late final List<MarkItem> _items = widget.questions[widget.index];
  late final Map<int, GlobalKey<_AnswerCardState>> _keys = {for (final i in _items) i.responseId: GlobalKey()};

  void _next() {
    final nav = Navigator.of(context);
    if (widget.index + 1 < widget.questions.length) {
      nav.pushReplacement(MaterialPageRoute<void>(
        builder: (_) => MarkByQuestionScreen(quizId: widget.quizId, questions: widget.questions, index: widget.index + 1),
      ));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That was the last question.')));
      nav.pop();
    }
  }

  Future<void> _saveAll() async {
    setState(() => _savingAll = true);
    var saved = 0;
    // One after another: each save recounts the student's total on the server.
    for (final i in _items) {
      if (await _keys[i.responseId]!.currentState?.saveIfFilled() ?? false) saved++;
    }
    if (!mounted) return;
    setState(() => _savingAll = false);
    final left = _items.where((i) => !_saved.contains(i.responseId)).length;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Saved $saved answer${saved == 1 ? '' : 's'}.${left > 0 ? ' $left still without marks.' : ''}')));
    if (left == 0) _next();
  }

  @override
  Widget build(BuildContext context) {
    final first = _items.first;
    final left = _items.where((i) => !_saved.contains(i.responseId)).length;
    return LeaveGuard(
      dirty: () => _edited.difference(_saved).isNotEmpty,
      message: 'Marks or notes you typed are not saved yet. Use "Save all with marks" first.',
      child: Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Question ${widget.index + 1} of ${widget.questions.length}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text('${_items.length} answer${_items.length == 1 ? '' : 's'} · $left left',
              style: const TextStyle(fontSize: 12, color: _muted)),
        ]),
        actions: [
          TextButton(onPressed: _savingAll ? null : _next, child: Text(left == 0 ? 'Next' : 'Skip')),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
            onPressed: _savingAll || left == 0 ? null : _saveAll,
            child: Text(_savingAll ? 'Saving…' : 'Save all with marks'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              first.question.isEmpty
                  ? Text('Question ${first.questionId}', style: const TextStyle(fontWeight: FontWeight.w700))
                  : ExamRichText(first.question,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink, height: 1.4)),
              if (first.questionImage != null) ExamImage(first.questionImage!, maxHeight: 200),
              if (first.questionFigure != null) QuestionFigure(first.questionFigure!),
              if (first.sheet.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Answers are on each student\'s answer sheet: mark paper by paper to see the pages.',
                      style: TextStyle(fontSize: 12.5, color: _amber)),
                ),
            ]),
          ),
          for (final item in _items)
            _AnswerCard(
              key: _keys[item.responseId],
              quizId: widget.quizId,
              item: item,
              showStudent: true,
              saved: _saved.contains(item.responseId),
              onSaved: () => setState(() => _saved.add(item.responseId)),
              onEdited: () => _edited.add(item.responseId),
            ),
        ],
      ),
    ));
  }
}

// ── Papers already marked: change marks ─────────────────────────────────────

/// A quiz's marked papers, newest first; open one to change the marks on its written answers.
/// The quiz's Results, as on the website: every paper with its status, marks, time taken and
/// hand-in time; filter by status, sort by marks or latest. Marked papers open for a re-mark,
/// papers awaiting marks open in the marking screen.
class ResultsScreen extends ConsumerStatefulWidget {
  const ResultsScreen({super.key, required this.quizId, required this.title, this.totalMark});

  final int quizId;
  final String title;

  /// The paper's total, shown as "/ 50" after each score when known.
  final String? totalMark;

  @override
  ConsumerState<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends ConsumerState<ResultsScreen> {
  final List<MarkedPaper> _papers = [];
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  String? _error;
  String? _status;
  bool _byMarks = true;

  /// The paper whose marking list is loading (spinner on its row); other taps wait.
  int? _opening;

  /// Drops pages still on the way when the filter or sort changes.
  int _generation = 0;

  void _refilter({String? status, bool? byMarks}) {
    setState(() {
      _status = status;
      _byMarks = byMarks ?? _byMarks;
    });
    _load(fresh: true);
  }

  Future<void> _open(MarkedPaper p) async {
    final nav = Navigator.of(context);
    if (p.marked) {
      await nav.push(MaterialPageRoute<void>(builder: (_) => MarkedPaperScreen(quizId: widget.quizId, paper: p)));
    } else if (p.status == 'partially_graded') {
      if (_opening != null) return;
      setState(() => _opening = p.resultId);
      final List<MarkPaper> papers;
      // Listened to while loading, so the auto-dispose list isn't dropped mid-request.
      final keep = ref.listenManual(markingQueueProvider(widget.quizId), (_, _) {});
      try {
        ref.invalidate(markingQueueProvider(widget.quizId));
        papers = await ref.read(markingQueueProvider(widget.quizId).future);
      } on DioException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
        return;
      } finally {
        keep.close();
        if (mounted) setState(() => _opening = null);
      }
      final i = papers.indexWhere((q) => q.resultId == p.resultId);
      if (!mounted) return;
      if (i < 0) {
        // The server gives each paper to one marker (normally the quiz's author).
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('This paper is in another teacher\'s marking list.')));
        return;
      }
      await nav.push(
          MaterialPageRoute<void>(builder: (_) => MarkPaperScreen(quizId: widget.quizId, papers: papers, index: i)));
    } else {
      return;
    }
    if (mounted) _load(fresh: true);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool fresh = false}) async {
    if (fresh) {
      _generation++;
      _papers.clear();
      _page = 0;
      _more = true;
    }
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await resultsPage(ref.read(studentDioProvider), widget.quizId, _page + 1,
          status: _status, byMarks: _byMarks);
      if (!mounted || generation != _generation) return;
      setState(() {
        _page++;
        _more = r.more;
        _papers.addAll(r.papers);
        _loading = false;
      });
    } on DioException catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = apiMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Results', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(widget.title, style: const TextStyle(fontSize: 12, color: _muted), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
        actions: [
          PopupMenuButton<bool>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _byMarks,
            onSelected: (v) => _refilter(status: _status, byMarks: v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: Text('Highest marks first')),
              PopupMenuItem(value: false, child: Text('Latest submitted first')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(fresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in resultFilters.entries)
                ChoiceChip(
                  label: Text(f.value),
                  selected: _status == f.key,
                  onSelected: (_) => _refilter(status: f.key),
                ),
            ]),
            const SizedBox(height: 8),
            const Text('You can change marks only on answers you marked yourself.',
                style: TextStyle(fontSize: 12.5, color: _muted)),
            const SizedBox(height: 8),
            for (final p in _papers) _resultCard(p),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ]),
              )
            else if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_more)
              Center(child: OutlinedButton(onPressed: _load, child: const Text('Load more')))
            else if (_papers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Text('No papers here yet. They appear as students start and submit the quiz.',
                    textAlign: TextAlign.center, style: TextStyle(color: _muted)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _resultCard(MarkedPaper p) {
    final awaiting = p.status == 'partially_graded';
    final colour = switch (p.status) {
      'passed' => _green,
      'failed' => _red,
      'partially_graded' => _amber,
      _ => _muted,
    };
    final total = widget.totalMark;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
      child: ListTile(
        title: Text(p.student.isEmpty ? 'Student' : p.student, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([
          p.statusLabel,
          if (p.minutes != null) '${p.minutes} min',
          p.submitted != null ? DateFormat('d MMM, h:mm a').format(p.submitted!) : 'Not submitted',
          // In the subtitle, not under the score, so the right side stays one line at large text sizes.
          if (awaiting) 'score is MCQ marks so far',
        ].join(' · '), style: TextStyle(color: colour)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(
            p.status == 'waiting' || p.score == null ? '—' : '${_n(p.score!)}${total != null ? ' / $total' : ''}',
            style: const TextStyle(fontWeight: FontWeight.w800, color: _ink),
          ),
          if (_opening == p.resultId)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (p.marked || awaiting)
            const Icon(Icons.chevron_right_rounded, color: _muted),
        ]),
        onTap: p.marked || awaiting ? () => _open(p) : null,
      ),
    );
  }
}

/// One marked paper: each written answer with its marks and note, to change.
class MarkedPaperScreen extends ConsumerStatefulWidget {
  const MarkedPaperScreen({super.key, required this.quizId, required this.paper});

  final int quizId;
  final MarkedPaper paper;

  @override
  ConsumerState<MarkedPaperScreen> createState() => _MarkedPaperScreenState();
}

class _MarkedPaperScreenState extends ConsumerState<MarkedPaperScreen> {
  final Set<int> _saved = {};
  final Set<int> _edited = {};

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final key = (quizId: widget.quizId, resultId: p.resultId, student: p.student);
    final answers = ref.watch(markedPaperProvider(key));
    return LeaveGuard(
      dirty: () => _edited.difference(_saved).isNotEmpty,
      message: 'New marks or notes you typed are not saved yet.',
      child: Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(p.student.isEmpty ? 'Marked paper' : p.student,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Answers as PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _sharePdf(context, ref, widget.quizId, p.resultId, p.student),
          ),
        ],
      ),
      body: answers.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => ref.invalidate(markedPaperProvider(key)), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (items) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Text('This paper has no written answers. Objective answers are marked automatically.',
                    textAlign: TextAlign.center, style: TextStyle(color: _muted)),
              )
            else
              _SheetPages(quizId: widget.quizId, resultId: p.resultId, pages: items.first.sheet, editable: false),
            for (final item in items)
              _AnswerCard(
                key: ValueKey(item.responseId),
                quizId: widget.quizId,
                item: item,
                remark: true,
                saved: _saved.contains(item.responseId),
                onSaved: () => setState(() => _saved.add(item.responseId)),
                onEdited: () => _edited.add(item.responseId),
              ),
          ],
        ),
      ),
    ));
  }
}
