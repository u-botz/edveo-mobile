import 'dart:async';

import 'package:edveo/core/links.dart';
import 'package:edveo/features/quizzes/data/providers/student_exams_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/data/answer_photo_check.dart';
import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:edveo/features/student/exams/data/exam_analysis.dart';
import 'package:edveo/features/student/exams/data/exam_backup.dart';
import 'package:edveo/features/student/exams/presentation/cbt.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

const _accent = Color(0xFF6154D9);
const _accentWash = Color(0xFFF1EFFB);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _amber = Color(0xFFD97706);
const _red = Color(0xFFDC2626);

enum _Save { saved, saving, failed }

/// Website limits (SubjectiveAnswerController).
const _maxPhotosPerAnswer = 5;
const _maxSheetPages = 20;
const _maxSheetBytes = 20 * 1024 * 1024;

/// Photos are shrunk before upload, like the website: a 12 MP original is slow on a phone connection.
Future<List<XFile>> _pickPhotos(ImageSource source, {required bool many}) async {
  final picker = ImagePicker();
  if (source == ImageSource.gallery && many) {
    return picker.pickMultiImage(maxWidth: 2000, maxHeight: 2000, imageQuality: 80);
  }
  final one = await picker.pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 80);
  return one == null ? const [] : [one];
}

enum _Pick { camera, gallery, pdf }

Future<_Pick?> _askSource(BuildContext context, {bool pdf = false}) => showModalBottomSheet<_Pick>(
  context: context,
  showDragHandle: true,
  builder: (sheet) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_rounded),
          title: const Text('Take a photo'),
          onTap: () => Navigator.pop(sheet, _Pick.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_rounded),
          title: const Text('Choose from gallery'),
          onTap: () => Navigator.pop(sheet, _Pick.gallery),
        ),
        if (pdf)
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_rounded),
            title: const Text('Choose a PDF'),
            subtitle: const Text('From a scanner app, up to 20 MB'),
            onTap: () => Navigator.pop(sheet, _Pick.pdf),
          ),
      ],
    ),
  ),
);

/// Taking an exam: one question at a time, answers saved to the server as the student goes (so
/// leaving or a dead phone keeps them), a countdown on the server's clock, and hand-in at time-up.
/// Written questions take typed text and/or answer photos; answer-sheet exams take uploaded pages,
/// with the upload window after the writing time. Ported from edufill-app's exam_screen.dart
/// (no CBT layout or on-phone backup).
class ExamAttemptScreen extends ConsumerStatefulWidget {
  const ExamAttemptScreen({super.key, required this.quizId, required this.resultId});

  final int quizId;
  final int resultId;

  @override
  ConsumerState<ExamAttemptScreen> createState() => _ExamAttemptScreenState();
}

class _ExamAttemptScreenState extends ConsumerState<ExamAttemptScreen> {
  late final ExamsApi _api = ref.read(examsApiProvider);
  late final Future<void> _loading = _load();

  late Exam _exam;
  late ExamClock _clock;
  late ExamAttempt _attempt;
  final Map<int, Object> _answers = {};
  final Set<int> _flagged = {};

  /// Bumped when a typed answer is cleared, so its field rebuilds empty.
  final Map<int, int> _cleared = {};
  int _index = 0;

  final QuestionClock _times = QuestionClock();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _times.pause, onShow: _times.resume);
  }

  /// Questions opened at least once — the palette's "not visited" is the rest.
  final Set<int> _visited = {};

  DateTime? _deadline;
  Timer? _tick;
  Timer? _draftTimer;
  Timer? _retry;
  _Save _save = _Save.saved;
  bool _pending = false;
  int _rev = 0;
  bool _submitting = false;

  /// Answers the server has not confirmed yet are copied to the phone at once, so no internet, the
  /// app closing or the phone dying loses nothing; the next open sends them.
  late final ExamBackup _backup = ref.read(examBackupProvider);

  void _backupNow() => unawaited(_backup.write(
        widget.resultId,
        ExamBackupData(
          answers: Map.of(_answers),
          answersPending: _pending,
          written: {for (final id in _writtenPending) id: _writtenFor(id).text},
          writtenPending: {..._writtenPending},
        ),
      ));

  // Written answers: typed text and photos, saved on their own route per question.
  final Map<int, WrittenAnswer> _written = {};
  final Map<int, TextEditingController> _text = {};
  final Map<int, Timer> _writtenTimers = {};
  final Set<int> _writtenPending = {};

  // Answer sheet: pages upload one at a time in the order taken, so page numbers follow the paper.
  final List<Upload> _pages = [];
  final List<XFile> _failedPages = [];
  Future<void> _pageQueue = Future.value();
  int _uploading = 0;

  /// Answer-sheet exams after the writing time: on-screen answers lock, pages can still go up.
  bool _uploadPhase = false;

  Future<void> _load() async {
    final (exam, clock) = await ref.read(examProvider(widget.quizId).future);
    final attempt = await _api.attempt(widget.quizId, widget.resultId);
    _exam = exam;
    _clock = clock;
    _attempt = attempt;
    _answers.addAll(attempt.draft);
    _written.addAll(attempt.written);
    _pages.addAll(attempt.sheet);
    // Answers that never reached the server last time are on the phone: they win over the
    // server's older draft and are sent straight away.
    final kept = await _backup.read(widget.resultId);
    if (kept != null && kept.pending) {
      if (kept.answersPending) {
        _answers
          ..clear()
          ..addAll(kept.answers);
        _pending = true;
      }
      for (final id in kept.writtenPending) {
        _writtenFor(id).text = kept.written[id] ?? '';
        _writtenPending.add(id);
      }
      _save = _Save.saving;
      Timer.run(() {
        if (_pending) unawaited(_saveDraft());
        for (final id in {..._writtenPending}) {
          unawaited(_saveWritten(id));
        }
      });
    }
    // Resuming: a question with a saved answer was clearly opened before.
    _visited.addAll([
      for (final q in attempt.questions)
        if (_done(q)) q.id,
      if (attempt.questions.isNotEmpty) attempt.questions.first.id,
    ]);
    if (attempt.questions.isNotEmpty) _times.show(attempt.questions.first.id);
    final mins = exam.minutes ?? 0;
    if (mins > 0 && attempt.startedAt != null) {
      _deadline = attempt.startedAt!.add(Duration(minutes: mins));
      // Came back after the writing time: straight to uploading, if the exam allows it.
      if (exam.answerSheet && exam.uploadMinutes > 0 && _deadline!.isBefore(clock.now())) {
        _uploadPhase = true;
        _deadline = _deadline!.add(Duration(minutes: exam.uploadMinutes));
      }
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick?.cancel();
    _draftTimer?.cancel();
    _retry?.cancel();
    for (final t in _writtenTimers.values) {
      t.cancel();
    }
    for (final c in _text.values) {
      c.dispose();
    }
    // Leaving with a change still waiting on its pause: send it now.
    if (!_submitting) {
      if (_pending) unawaited(_api.saveDraft(widget.quizId, widget.resultId, Map.of(_answers)).catchError((_) {}));
      for (final id in _writtenPending) {
        unawaited(_api.saveWritten(widget.quizId, widget.resultId, id, _writtenFor(id)).catchError((_) {}));
      }
    }
    super.dispose();
  }

  Duration? get _left => _deadline?.difference(_clock.now());

  void _onTick() {
    final left = _left;
    if (left == null || !mounted) return;
    if (left <= Duration.zero && !_submitting) {
      if (_exam.answerSheet && _exam.uploadMinutes > 0 && !_uploadPhase) {
        // On-screen answers lock now: the last ones still waiting to save go first.
        if (_draftTimer?.isActive ?? false) {
          _draftTimer!.cancel();
          unawaited(_saveDraft());
        }
        setState(() {
          _uploadPhase = true;
          _deadline = _deadline!.add(Duration(minutes: _exam.uploadMinutes));
        });
        return;
      }
      _tick?.cancel();
      unawaited(_submit(auto: true));
      return;
    }
    setState(() {});
  }

  // ── Saving as the student goes ──

  void _setAnswer(ExamQuestion q, Object? value) {
    if (_uploadPhase) return;
    setState(() => value == null ? _answers.remove(q.id) : _answers[q.id] = value);
    _pending = true;
    _rev++;
    _backupNow(); // on the phone at once; the server copy follows after the pause
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 1200), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (_submitting || !mounted || _uploadPhase) return;
    final rev = _rev;
    setState(() => _save = _Save.saving);
    try {
      await _api.saveDraft(widget.quizId, widget.resultId, _answers);
      if (rev == _rev) _pending = false;
      _backupNow();
      if (mounted) setState(() => _save = _pending || _writtenPending.isNotEmpty ? _Save.saving : _Save.saved);
      _retry?.cancel();
    } catch (e) {
      if (!mounted) return;
      if (statusOf(e) == 409) return; // time is up on the server: the tick hands the paper in
      setState(() => _save = _Save.failed);
      // Usually no internet: try again shortly. Submit still carries every answer.
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 8), () => _pending ? _saveDraft() : null);
    }
  }

  // ── Written answers ──

  WrittenAnswer _writtenFor(int id) => _written.putIfAbsent(id, WrittenAnswer.new);

  TextEditingController _controllerFor(ExamQuestion q) =>
      _text.putIfAbsent(q.id, () => TextEditingController(text: _writtenFor(q.id).text));

  void _onWrittenText(ExamQuestion q, String text) {
    _writtenFor(q.id).text = text;
    _writtenPending.add(q.id);
    _backupNow();
    _writtenTimers[q.id]?.cancel();
    _writtenTimers[q.id] = Timer(const Duration(milliseconds: 800), () => _saveWritten(q.id));
    setState(() {});
  }

  /// The error when the save failed (also handled here), so submitting can stop on it.
  Future<Object?> _saveWritten(int id) async {
    _writtenTimers.remove(id)?.cancel();
    final text = _writtenFor(id).text;
    if (mounted) setState(() => _save = _Save.saving);
    try {
      await _api.saveWritten(widget.quizId, widget.resultId, id, _writtenFor(id));
      // A change made while this was on its way is still pending.
      if (_writtenFor(id).text == text) _writtenPending.remove(id);
      _backupNow();
      if (mounted) setState(() => _save = _pending || _writtenPending.isNotEmpty ? _Save.saving : _Save.saved);
      return null;
    } catch (e) {
      if (mounted && statusOf(e) != 409) {
        setState(() => _save = _Save.failed);
        // Usually no internet: try again shortly.
        _writtenTimers[id] = Timer(const Duration(seconds: 8), () => _saveWritten(id));
      }
      return e;
    }
  }

  Future<void> _addAnswerPhotos(ExamQuestion q) async {
    final a = _writtenFor(q.id);
    final room = _maxPhotosPerAnswer - a.images.length - _uploading;
    if (room <= 0) return;
    final pick = await _askSource(context);
    if (pick == null) return;
    final files = (await _pickPhotos(
      pick == _Pick.camera ? ImageSource.camera : ImageSource.gallery,
      many: true,
    )).take(room).toList();
    for (final f in files) {
      if (!await _photoReadable(f)) continue;
      setState(() => _uploading++);
      try {
        a.images.add(await _api.uploadAnswerPhoto(widget.quizId, widget.resultId, q.id, f.path, f.name));
        // The answer row lists its photos: save it so the teacher sees the new one.
        await _saveWritten(q.id);
      } catch (e) {
        _say(apiMessage(e));
      } finally {
        if (mounted) setState(() => _uploading--);
      }
    }
  }

  /// A photo nobody can read loses marks: a dark or blurry one asks to be retaken first.
  /// True when it should be uploaded.
  Future<bool> _photoReadable(XFile f) async {
    final problem = await checkAnswerPhoto(await f.readAsBytes());
    if (problem == null || !mounted) return true;
    final upload = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(problem.message),
        content: const Text(
          'Your teacher may not be able to read it. Take the photo again in good light, holding the phone steady.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Upload anyway')),
          FilledButton(onPressed: () => Navigator.pop(d, false), child: const Text('Retake')),
        ],
      ),
    );
    return upload ?? false;
  }

  /// The server deletes photos and pages by their place in the list, so only one delete runs at a
  /// time: a second one sent before the first lands (or after it fails) would hit the wrong file.
  bool _deleting = false;

  Future<void> _removeAnswerPhoto(ExamQuestion q, int index) async {
    if (_deleting) return;
    final a = _writtenFor(q.id);
    final removed = a.images.removeAt(index);
    setState(() => _deleting = true);
    try {
      await _api.deleteAnswerPhoto(widget.quizId, widget.resultId, q.id, index);
      // A text save already on its way carries the old photo list: save the current one after it.
      if (mounted) unawaited(_saveWritten(q.id));
    } catch (e) {
      if (mounted) setState(() => a.images.insert(index, removed));
      _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  // ── Answer sheet pages ──

  int get _pageRoom => _maxSheetPages - _pages.length - _uploading - _failedPages.length;

  Future<void> _addPages() async {
    if (_pageRoom <= 0) return _say('Only $_maxSheetPages pages can be uploaded.');
    final pick = await _askSource(context, pdf: true);
    if (pick == null || !mounted) return;
    switch (pick) {
      case _Pick.pdf:
        final f = (await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
        ))?.files.singleOrNull;
        if (f == null || f.path == null) return;
        if (f.size > _maxSheetBytes) return _say('${f.name} is larger than 20 MB.');
        _queuePage(XFile(f.path!, name: f.name));
      case _Pick.gallery:
        final files = await _pickPhotos(ImageSource.gallery, many: true);
        if (files.length > _pageRoom) _say('Only $_maxSheetPages pages can be uploaded.');
        for (final f in files.take(_pageRoom)) {
          if (await _photoReadable(f)) _queuePage(f);
        }
      case _Pick.camera:
        // Page after page: each one uploads in the background while the next is taken.
        while (mounted && _pageRoom > 0 && !_submitting) {
          final shot = (await _pickPhotos(ImageSource.camera, many: false)).firstOrNull;
          if (shot == null) return;
          if (!await _photoReadable(shot)) continue; // Retake
          _queuePage(shot);
          if (_pageRoom <= 0 || !mounted) return;
          final next = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text('Page ${_pages.length + _uploading} added'),
              content: const Text('Take a photo of the next page?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Done')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Next page')),
              ],
            ),
          );
          if (next != true) return;
        }
    }
  }

  void _queuePage(XFile f) {
    setState(() => _uploading++);
    _pageQueue = _pageQueue.then((_) => _uploadPage(f));
  }

  Future<void> _uploadPage(XFile f) async {
    try {
      final up = await _api.uploadSheetPage(widget.quizId, widget.resultId, f.path, f.name);
      if (mounted) setState(() => _pages.add(up));
    } catch (e) {
      if (mounted) setState(() => _failedPages.add(f));
      _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _uploading--);
    }
  }

  void _retryPage(XFile f) {
    setState(() => _failedPages.remove(f));
    _queuePage(f);
  }

  /// Time is up: a page that failed gets one more try, and uploads still running finish first,
  /// inside the server's 60-second grace.
  Future<void> _finishUploads() async {
    List.of(_failedPages).forEach(_retryPage);
    for (var i = 0; i < 180 && _uploading > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> _removePage(int index) async {
    if (_deleting) return;
    final removed = _pages.removeAt(index);
    setState(() => _deleting = true);
    try {
      await _api.deleteSheetPage(widget.quizId, widget.resultId, index);
    } catch (e) {
      if (mounted) setState(() => _pages.insert(index, removed));
      _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  // ── Handing in ──

  bool _done(ExamQuestion q) => q.written ? !(_written[q.id]?.isEmpty ?? true) : isAnswered(_answers[q.id]);

  int get _answeredCount => _attempt.questions.where(_done).length;

  /// The server refuses a paper with a written question and no answer sheet, as the website does.
  bool get _sheetRequired => _exam.answerSheet && _pages.isEmpty && _attempt.questions.any((q) => q.written);

  /// Why Submit is off on the answer-sheet screen, or null when it can be pressed.
  String? get _sheetHint => _uploading > 0
      ? 'Wait for the upload to finish.'
      : _failedPages.isNotEmpty
      ? 'Retry or remove the page that did not upload.'
      : _sheetRequired
      ? 'Upload your written answers to submit.'
      : null;

  Future<void> _submit({bool auto = false}) async {
    if (_submitting) return;
    if (!auto && _exam.answerSheet && _sheetHint != null) return;
    if (!auto) {
      final unanswered = _attempt.questions.length - _answeredCount;
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Submit exam?'),
          content: _exam.cbt && !_exam.answerSheet
              // CBT: the NTA check — answered, not answered and marked for each section.
              ? SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CbtSummaryTable(stats: _sectionStats()),
                      const SizedBox(height: 12),
                      Text(
                        unanswered > 0
                            ? '$unanswered question${unanswered == 1 ? ' is' : 's are'} not answered. You cannot change your answers after submitting.'
                            : 'You cannot change your answers after submitting.',
                      ),
                    ],
                  ),
                )
              : Text(
                  _exam.answerSheet
                      ? (_pages.isEmpty
                            ? 'You have not uploaded any pages. Submit anyway?'
                            : 'You have uploaded ${_pages.length} page${_pages.length == 1 ? '' : 's'}. You cannot change them after submitting.')
                      : [
                          'Answered: $_answeredCount of ${_attempt.questions.length}',
                          if (unanswered > 0) 'Not answered: $unanswered',
                          if (_flagged.isNotEmpty) 'Marked for review: ${_flagged.length}',
                          '\nYou cannot change your answers after submitting.',
                        ].join('\n'),
                ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep working')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Submit'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _submitting = true);
    _tick?.cancel();
    _draftTimer?.cancel();
    _retry?.cancel();
    // On-screen answers travel in the submit itself; written ones are saved on their own route.
    final answers = {
      for (final q in _attempt.questions)
        if (!q.written && isAnswered(_answers[q.id])) q.id: _answers[q.id]!,
    };
    try {
      if (auto) await _finishUploads();
      // Written answers still waiting on their pause, or that failed to save, go first, or the
      // teacher never sees them.
      for (final id in {..._writtenTimers.keys, ..._writtenPending}) {
        final e = await _saveWritten(id);
        // No internet or a server hiccup: hand in later rather than without this answer. A refusal
        // (closed attempt) goes on: the submit reports it.
        final status = e == null ? 0 : statusOf(e);
        if (e != null && (status == null || status >= 500)) throw e;
      }
      for (final t in _writtenTimers.values) {
        t.cancel(); // a failed save above set a retry: the submit carries on without it
      }
      _times.pause();
      await _api.submit(widget.quizId, widget.resultId, answers, _flagged, _times.ms);
      _pending = false;
      _showResult();
    } catch (e) {
      final status = statusOf(e);
      if (status == 400 || status == 409) {
        // Already handed in (time ran out on the server, or another device): show the result.
        _pending = false;
        _showResult();
        return;
      }
      if (status == 422 && (auto || (_left != null && _left! <= Duration.zero))) {
        // Too late to hand in from here: the server hands the paper in itself from the saved
        // answers within a few minutes.
        _pending = false;
        unawaited(_backup.clear(widget.resultId));
        ref.invalidate(studentExamsProvider);
        _say('Time is up. Your paper is handed in automatically — the result shows in a few minutes.');
        if (mounted) context.pop();
        return;
      }
      if (!mounted) return;
      setState(() => _submitting = false);
      _times.resume(); // still on the paper
      if (auto && status == null) {
        // Time is up with no internet: hand in again every 10 s until it goes through.
        _say("Time is up, but there's no internet. Your answers are handed in as soon as it's back.");
        _retry = Timer(const Duration(seconds: 10), () => mounted ? _submit(auto: true) : null);
        return;
      }
      if (_deadline != null) _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
      _say(status == null ? "Couldn't submit — no internet. Try again." : apiMessage(e));
    }
  }

  void _showResult() {
    unawaited(_backup.clear(widget.resultId)); // handed in: the phone's copy has done its job
    ref.invalidate(studentExamsProvider);
    if (mounted) context.pushReplacement('/student/exams/${widget.quizId}/result/${widget.resultId}');
  }

  void _say(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Leave the exam?'),
        content: Text(
          [
            _save == _Save.failed ? 'Some answers have not reached the server yet.' : 'Your answers are saved.',
            (_exam.minutes ?? 0) > 0
                ? 'The timer keeps running — come back before it ends to carry on.'
                : 'You can come back and carry on.',
          ].join(' '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Leave')),
        ],
      ),
    );
    return ok ?? false;
  }

  /// Every move between questions goes through here, so "visited" is always right.
  void _go(int index) => setState(() {
    _index = index.clamp(0, _attempt.questions.length - 1);
    _visited.add(_attempt.questions[_index].id);
    _times.show(_attempt.questions[_index].id);
  });

  CbtStatus _statusAt(int i) {
    final q = _attempt.questions[i];
    return cbtStatus(visited: _visited.contains(q.id), answered: _done(q), marked: _flagged.contains(q.id));
  }

  List<CbtStats> _sectionStats() => [
    for (final s in cbtSections(_attempt.questions)) CbtStats(s.title, s.indexes.map(_statusAt)),
  ];

  void _toggleMark(ExamQuestion q) =>
      setState(() => _flagged.contains(q.id) ? _flagged.remove(q.id) : _flagged.add(q.id));

  void _clearResponse(ExamQuestion q) {
    _cleared[q.id] = (_cleared[q.id] ?? 0) + 1;
    _setAnswer(q, null);
  }

  /// The NTA palette: each question's state, grouped by section, with the legend (and the section
  /// summary when the exam asks for it).
  Future<void> _openPalette() async {
    final questions = _attempt.questions;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final groups = <String?, List<int>>{};
        for (final (i, q) in questions.indexed) {
          groups.putIfAbsent(q.section, () => []).add(i);
        }
        final statuses = [for (var i = 0; i < questions.length; i++) _statusAt(i)];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_answeredCount of ${questions.length} answered',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: _ink),
                  ),
                  const SizedBox(height: 10),
                  CbtLegend(counts: {for (final s in CbtStatus.values) s: statuses.where((x) => x == s).length}),
                  if (_exam.cbt && _exam.showSectionSummary) ...[
                    const SizedBox(height: 14),
                    CbtSummaryTable(stats: _sectionStats()),
                  ],
                  for (final entry in groups.entries) ...[
                    const SizedBox(height: 14),
                    if (entry.key != null) ...[
                      Text(
                        entry.key!,
                        style: const TextStyle(fontWeight: FontWeight.w800, color: _ink),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final i in entry.value)
                          CbtCell(
                            number: i + 1,
                            status: statuses[i],
                            current: i == _index,
                            onTap: () => Navigator.pop(sheet, i),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
    if (picked != null) _go(picked);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator(color: _accent)),
          );
        }
        if (snap.hasError) {
          final status = statusOf(snap.error!);
          if (status == 400) {
            // Handed in already (from another device, or by the server at time-up).
            WidgetsBinding.instance.addPostFrameCallback((_) => _showResult());
            return const Scaffold(body: SizedBox.shrink());
          }
          return Scaffold(
            appBar: AppBar(title: const Text('Exam')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  apiMessage(snap.error!),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted),
                ),
              ),
            ),
          );
        }
        return _examView();
      },
    );
  }

  PreferredSizeWidget _appBar({bool palette = true}) {
    final left = _left;
    final lowTime = left != null && left < const Duration(minutes: 5);
    return AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _exam.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(switch (_save) {
            _Save.saved => 'All answers saved',
            _Save.saving => 'Saving…',
            _Save.failed => 'Not saved — retrying',
          }, style: TextStyle(fontSize: 11.5, color: _save == _Save.failed ? _red : _muted)),
        ],
      ),
      actions: [
        if (left != null)
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: lowTime ? const Color(0xFFFEE2E2) : _accentWash,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.timer_outlined, size: 16, color: lowTime ? _red : _accent),
                const SizedBox(width: 4),
                Text(
                  countdown(left),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: lowTime ? _red : _accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        if (palette)
          IconButton(tooltip: 'All questions', onPressed: _openPalette, icon: const Icon(Icons.grid_view_rounded)),
      ],
    );
  }

  /// Leaving asks first: the timer keeps running.
  Widget _guard(Widget child) => PopScope(
    canPop: _submitting,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      // Navigator.pop goes through even though canPop is false.
      if (await _confirmLeave() && mounted) context.pop();
    },
    child: child,
  );

  Widget _examView() {
    if (_exam.answerSheet) return _guard(_answerSheetView());
    final qs = _attempt.questions;
    if (qs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(_exam.title)),
        body: const Center(
          child: Text('This exam has no questions yet.', style: TextStyle(color: _muted)),
        ),
      );
    }
    final q = qs[_index];
    final last = _index == qs.length - 1;
    final cbt = _exam.cbt;
    final sections = cbt ? cbtSections(qs) : const <CbtSection>[];
    final negative = q.sectionNegative ?? _exam.negativeMarking;
    return _guard(
      Scaffold(
        backgroundColor: Colors.white,
        appBar: _appBar(),
        body: Column(
          children: [
            LinearProgressIndicator(
              value: _answeredCount / qs.length,
              minHeight: 3,
              color: _accent,
              backgroundColor: _line,
            ),
            if (sections.length > 1) _sectionTabs(sections, q),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  if (_index == 0 && _exam.paper.isNotEmpty) ..._paperFiles(),
                  if (cbt)
                    // The NTA info bar: section, marking scheme, and the section's time when it has one.
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          if (q.section != null)
                            Text(
                              'Section: ${q.section}',
                              style: const TextStyle(fontSize: 12.5, color: _ink, fontWeight: FontWeight.w700),
                            ),
                          Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(text: 'Marks: '),
                                TextSpan(
                                  text: markingScheme(q.marks, negative),
                                  style: TextStyle(
                                    color: (negative ?? 0) > 0 ? _red : _accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(fontSize: 12.5, color: _muted),
                          ),
                          if (q.sectionMinutes > 0)
                            Text(
                              'Section time: ${q.sectionMinutes} min',
                              style: const TextStyle(fontSize: 12.5, color: _muted),
                            ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            'Question ${_index + 1} of ${qs.length}',
                            '${q.marks == q.marks.truncateToDouble() ? q.marks.toInt() : q.marks} mark${q.marks == 1 ? '' : 's'}',
                            if (q.section != null && !cbt) q.section!,
                          ].join(' · '),
                          style: const TextStyle(fontSize: 12.5, color: _muted, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (cbt && _flagged.contains(q.id))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: CbtColors.marked, borderRadius: BorderRadius.circular(20)),
                          child: const Text(
                            'Marked for review',
                            style: TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w700),
                          ),
                        )
                      // CBT marks with its own button below.
                      else if (!cbt)
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: _flagged.contains(q.id) ? _amber : _muted),
                          onPressed: () => _toggleMark(q),
                          icon: Icon(
                            _flagged.contains(q.id) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                            size: 18,
                          ),
                          label: Text(_flagged.contains(q.id) ? 'Marked' : 'Mark for review'),
                        ),
                    ],
                  ),
                  if (q.sectionNote != null && (_index == 0 || qs[_index - 1].sectionNote != q.sectionNote))
                    _Note(q.sectionNote!),
                  if (q.directions != null && q.directions!.isNotEmpty) _Note(q.directions!),
                  if (orChoiceNote(qs, _index) case final or?) _Note(or, warn: true),
                  const SizedBox(height: 8),
                  ExamRichText(q.text, style: const TextStyle(fontSize: 16, color: _ink, height: 1.45)),
                  if (q.figureSvg != null) QuestionFigure(q.figureSvg!),
                  if (q.imageUrl != null) ExamImage(q.imageUrl!),
                  const SizedBox(height: 18),
                  _answerInput(q),
                  // CBT has Clear answer in its bottom bar.
                  if (!cbt && !q.written && isAnswered(_answers[q.id]))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(onPressed: () => _clearResponse(q), child: const Text('Clear answer')),
                    ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _bottomBar(
          cbt
              ? _cbtButtons(q, last)
              : Row(
                  children: [
                    OutlinedButton(
                      onPressed: _index == 0 ? null : () => _go(_index - 1),
                      child: const Text('Previous'),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _accent),
                      onPressed: _submitting || _uploading > 0 ? null : () => last ? _submit() : _go(_index + 1),
                      child: Text(last ? (_submitting ? 'Submitting…' : 'Submit') : 'Next'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _bottomBar(Widget child) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _line)),
      ),
      child: child,
    ),
  );

  /// Section tabs across the top (Physics · Chemistry · Biology), each with answered / total;
  /// tapping one jumps to its first question.
  Widget _sectionTabs(List<CbtSection> sections, ExamQuestion current) => SizedBox(
    height: 48 * MediaQuery.textScalerOf(context).scale(1),
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      children: [
        for (final s in sections)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                '${s.title}  ${s.indexes.where((i) => _done(_attempt.questions[i])).length}/${s.indexes.length}',
              ),
              selected: s.id == current.sectionId,
              onSelected: (_) => _go(s.first),
            ),
          ),
      ],
    ),
  );

  /// The NTA buttons: Mark for review & next, Clear answer; then Back, the palette, Save & next.
  Widget _cbtButtons(ExamQuestion q, bool last) {
    final marked = _flagged.contains(q.id);
    final busy = _submitting || _uploading > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: CbtColors.marked,
                side: const BorderSide(color: CbtColors.marked),
              ),
              onPressed: busy
                  ? null
                  : () {
                      _toggleMark(q);
                      if (!last) _go(_index + 1);
                    },
              icon: Icon(marked ? Icons.flag_rounded : Icons.outlined_flag_rounded, size: 18),
              label: Text(marked ? 'Unmark' : 'Mark for review & next'),
            ),
            TextButton(
              onPressed: busy || q.written || !isAnswered(_answers[q.id]) ? null : () => _clearResponse(q),
              child: const Text('Clear answer'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.outlined(
              tooltip: 'Previous question',
              onPressed: _index == 0 || busy ? null : () => _go(_index - 1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Questions: $_answeredCount of ${_attempt.questions.length} answered',
              onPressed: _openPalette,
              icon: const Icon(Icons.grid_view_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: CbtColors.answered),
                onPressed: busy ? null : () => last ? _submit() : _go(_index + 1),
                child: Text(last ? (_submitting ? 'Submitting…' : 'Submit') : 'Save & next'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _answerInput(ExamQuestion q) {
    final value = _answers[q.id];
    Widget choice(String label, bool selected, VoidCallback onTap, {String? image, bool multi = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? _accentWash : Colors.white,
            border: Border.all(color: selected ? _accent : _line, width: selected ? 2 : 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                multi
                    ? (selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded)
                    : (selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                color: selected ? _accent : const Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (label.isNotEmpty)
                      ExamRichText(
                        label,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: _ink),
                      ),
                    if (image != null) ExamImage(image, maxHeight: 140),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (q.written) return _writtenInput(q);
    if (q.trueFalse) {
      return Column(
        children: [
          choice('True', value == true, () => _setAnswer(q, value == true ? null : true)),
          choice('False', value == false, () => _setAnswer(q, value == false ? null : false)),
        ],
      );
    }
    if (q.match) return _matchInput(q, value);
    if (q.options.isNotEmpty) {
      if (q.multiSelect) {
        final picked = value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
        return Column(
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Pick all that apply.', style: TextStyle(fontSize: 12.5, color: _muted)),
            ),
            for (final o in q.options)
              choice(
                o.text,
                picked['${o.id}'] == true,
                () {
                  picked['${o.id}'] = picked['${o.id}'] != true;
                  _setAnswer(q, picked.values.any((v) => v == true) ? picked : null);
                },
                image: o.imageUrl,
                multi: true,
              ),
          ],
        );
      }
      return Column(
        children: [
          for (final o in q.options)
            choice(
              o.text,
              '$value' == '${o.id}',
              () => _setAnswer(q, '$value' == '${o.id}' ? null : o.id),
              image: o.imageUrl,
            ),
        ],
      );
    }
    // numerical, fill in the blank
    return TextFormField(
      key: ValueKey('typed-${q.id}-${_cleared[q.id] ?? 0}'),
      initialValue: value is String ? value : (value == null ? '' : '$value'),
      keyboardType: q.numeric ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        hintText: q.numeric ? 'Enter a number' : 'Type your answer',
        helperText: q.blank ? 'Not case-sensitive.' : null,
      ),
      onChanged: (t) => _setAnswer(q, t.trim().isEmpty ? null : t),
    );
  }

  Widget _writtenInput(ExamQuestion q) {
    final a = _writtenFor(q.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controllerFor(q),
          minLines: 6,
          maxLines: 14,
          maxLength: 10000,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Type your answer here…',
            alignLabelWithHint: true,
          ),
          onChanged: (t) => _onWrittenText(q, t),
        ),
        const SizedBox(height: 8),
        Text(
          'Handwritten answer photos (${a.images.length}/$_maxPhotosPerAnswer)',
          style: const TextStyle(fontWeight: FontWeight.w700, color: _ink),
        ),
        const SizedBox(height: 8),
        _photoGrid(
          urls: [for (final i in a.images) i.url],
          onRemove: (i) => _removeAnswerPhoto(q, i),
          onAdd: a.images.length + _uploading < _maxPhotosPerAnswer ? () => _addAnswerPhotos(q) : null,
          addLabel: 'Add photo',
        ),
      ],
    );
  }

  Widget _photoGrid({
    required List<String> urls,
    required void Function(int) onRemove,
    required VoidCallback? onAdd,
    required String addLabel,
  }) {
    const size = 96.0;
    bool pdf(String url) => Uri.tryParse(url)?.path.toLowerCase().endsWith('.pdf') ?? false;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (i, url) in urls.indexed)
          Stack(
            children: [
              GestureDetector(
                onTap: () => pdf(url) ? openExternal(context, url) : _viewImage(url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: pdf(url)
                      ? Container(
                          width: size,
                          height: size,
                          color: const Color(0xFFFEE2E2),
                          child: const Icon(Icons.picture_as_pdf_rounded, color: _red),
                        )
                      : Image.network(url, width: size, height: size, fit: BoxFit.cover),
                ),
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
              if (!_submitting)
                Positioned(
                  right: 0,
                  top: 0,
                  child: IconButton(
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => onRemove(i),
                    icon: const CircleAvatar(
                      radius: 12,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        for (var i = 0; i < _uploading; i++)
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: const Color(0xFFF9FAFB), borderRadius: BorderRadius.circular(10)),
            child: const Center(child: CircularProgressIndicator(strokeWidth: 2, color: _accent)),
          ),
        if (onAdd != null)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onAdd,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                border: Border.all(color: _accent),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_a_photo_rounded, color: _accent),
                  const SizedBox(height: 4),
                  Text(
                    addLabel,
                    style: const TextStyle(fontSize: 11, color: _accent, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  void _viewImage(String url) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: InteractiveViewer(maxScale: 5, child: Center(child: Image.network(url))),
      ),
    ),
  );

  /// The question paper uploaded as files: PDFs open outside, photos show here.
  List<Widget> _paperFiles() => [
    const Text(
      'Question paper',
      style: TextStyle(fontWeight: FontWeight.w800, color: _ink),
    ),
    const SizedBox(height: 8),
    for (final p in _exam.paper)
      (Uri.tryParse(p.url)?.path.toLowerCase().endsWith('.pdf') ?? false)
          ? ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.picture_as_pdf_rounded, color: _red),
              title: Text(p.name),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => openExternal(context, p.url),
            )
          : Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => _viewImage(p.url),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(p.url)),
              ),
            ),
    const SizedBox(height: 12),
  ];

  /// Answer-sheet exams: the questions on one page (choice ones answered here), and the written
  /// answers uploaded as pages. Same as the website's answer-sheet layout.
  Widget _answerSheetView() {
    final qs = _attempt.questions;
    final onScreen = qs.any((q) => !q.written);
    final hint = _sheetHint;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _appBar(palette: false),
      body: Column(
        children: [
          if (_uploadPhase)
            Container(
              width: double.infinity,
              color: const Color(0xFFFEF3C7),
              padding: const EdgeInsets.all(12),
              child: Text(
                onScreen
                    ? 'Writing time is over. Your on-screen answers are locked. Upload all your pages before the timer ends.'
                    : 'Writing time is over. Upload all your pages before the timer ends.',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                Text(
                  onScreen
                      ? 'Answer the choice and short-answer questions here. Write the rest on paper, numbering each answer, then upload every page in order.'
                      : 'Write your answers on paper, numbering each one, then upload every page in order.',
                  style: const TextStyle(fontSize: 13.5, color: _ink, height: 1.4),
                ),
                const SizedBox(height: 16),
                if (_exam.paper.isNotEmpty) ..._paperFiles(),
                if (qs.isNotEmpty) ...[
                  const Text(
                    'Questions',
                    style: TextStyle(fontWeight: FontWeight.w800, color: _ink),
                  ),
                  const SizedBox(height: 8),
                  for (final (i, q) in qs.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (q.sectionNote != null && (i == 0 || qs[i - 1].sectionNote != q.sectionNote))
                            _Note(q.sectionNote!),
                          if (q.directions != null && q.directions!.isNotEmpty) _Note(q.directions!),
                          if (orChoiceNote(qs, i) case final or?) _Note(or, warn: true),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${i + 1}. ', style: const TextStyle(fontSize: 15, color: _ink)),
                              Expanded(
                                child: ExamRichText(
                                  q.text,
                                  style: const TextStyle(fontSize: 15, color: _ink, height: 1.45),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${q.marks == q.marks.truncateToDouble() ? q.marks.toInt() : q.marks} marks',
                            style: const TextStyle(fontSize: 12, color: _muted),
                          ),
                          if (q.figureSvg != null) QuestionFigure(q.figureSvg!),
                          if (q.imageUrl != null) ExamImage(q.imageUrl!),
                          if (!q.written) ...[
                            const SizedBox(height: 8),
                            // Locked in upload time, as on the website.
                            IgnorePointer(
                              ignoring: _uploadPhase,
                              child: Opacity(opacity: _uploadPhase ? 0.6 : 1, child: _answerInput(q)),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Your answer sheet (${_pages.length}/$_maxSheetPages)',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: _ink),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Photos or a PDF of your written answers, in page order.',
                  style: TextStyle(fontSize: 12.5, color: _muted),
                ),
                const SizedBox(height: 8),
                _photoGrid(
                  urls: [for (final p in _pages) p.url],
                  onRemove: _removePage,
                  onAdd: _pageRoom > 0 && !_submitting ? _addPages : null,
                  addLabel: 'Add pages',
                ),
                for (final f in _failedPages)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.error_outline_rounded, color: _red),
                    title: Text("${f.name} didn't upload"),
                    subtitle: const Text('Check your connection and try again.'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(onPressed: _submitting ? null : () => _retryPage(f), child: const Text('Retry')),
                        IconButton(
                          tooltip: 'Remove',
                          onPressed: _submitting ? null : () => setState(() => _failedPages.remove(f)),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hint != null && !_submitting) ...[
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12.5, color: _muted),
                    ),
                    const SizedBox(height: 6),
                  ],
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: _accent),
                    onPressed: _submitting || hint != null ? null : () => _submit(),
                    child: Text(_submitting ? 'Submitting…' : 'Submit answer sheet'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Each left item gets a dropdown of the right-hand items; the answer is `{pairId: rightText}`.
  Widget _matchInput(ExamQuestion q, Object? value) {
    final picked = value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
    // Stable per question, like the website, so the right column is not in answer order.
    final rights = {
      for (final p in q.pairs)
        if (p.right != null) p.right!,
    }.toList()..sort((a, b) => ((a.codeUnitAt(0) * 31 + q.id) % 97).compareTo((b.codeUnitAt(0) * 31 + q.id) % 97));
    return Column(
      children: [
        for (final p in q.pairs)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: ExamRichText(p.left, style: const TextStyle(fontSize: 14.5, color: _ink)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('match-${q.id}-${p.id}-${_cleared[q.id] ?? 0}'),
                    isExpanded: true,
                    initialValue: rights.contains(picked['${p.id}']) ? picked['${p.id}'] as String : null,
                    hint: const Text('Choose'),
                    decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                    items: [
                      for (final r in rights)
                        DropdownMenuItem(
                          value: r,
                          child: Text(examPlainText(r), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (r) {
                      picked['${p.id}'] = r;
                      _setAnswer(q, picked.values.any((v) => v is String && v.isNotEmpty) ? picked : null);
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.warn = false});

  final String text;

  /// Amber, for a rule the student must not miss (the OR choice).
  final bool warn;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: warn ? const Color(0xFFFFFBEB) : const Color(0xFFF9FAFB),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: warn ? _amber.withValues(alpha: 0.35) : _line),
    ),
    child: ExamRichText(
      text,
      style: TextStyle(fontSize: 13.5, color: warn ? const Color(0xFFB45309) : _ink, height: 1.4),
    ),
  );
}
