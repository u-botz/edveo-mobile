import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/bank_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _brand = Color(0xFF4F46E5);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);

/// Picks published question-bank questions and adds them to the quiz. Pops true when any were added.
class BankPickerScreen extends ConsumerStatefulWidget {
  const BankPickerScreen({super.key, required this.quizId});

  final int quizId;

  @override
  ConsumerState<BankPickerScreen> createState() => _BankPickerScreenState();
}

class _BankPickerScreenState extends ConsumerState<BankPickerScreen> {
  final _search = TextEditingController();
  final _count = TextEditingController(text: '10');
  BankFilter _filter = const BankFilter();
  List<BankLevel> _exams = const [], _subjects = const [], _chapters = const [];
  List<BankQuestion>? _questions;
  String? _error;
  final Set<int> _picked = {};
  bool _adding = false;

  /// Drops answers to filters the teacher has since changed.
  int _generation = 0;

  BankApi get _api => ref.read(bankApiProvider);

  @override
  void initState() {
    super.initState();
    _api.levels('exams').then((l) => mounted ? setState(() => _exams = l) : null, onError: (_) {});
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _count.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _questions = null;
      _error = null;
    });
    try {
      final qs = await _api.questions(_filter);
      if (mounted && generation == _generation) setState(() => _questions = qs);
    } on DioException catch (e) {
      if (mounted && generation == _generation) setState(() => _error = apiMessage(e));
    }
  }

  // Ticks stay across filter changes, as on the website, so one visit can mix chapters and levels.
  void _refilter(BankFilter f) {
    _filter = f;
    _load();
  }

  // Picking a level clears the levels below it, as on the website.
  Future<void> _pickExam(int? id) async {
    setState(() => _subjects = _chapters = const []);
    _refilter(BankFilter(examId: id, difficulty: _filter.difficulty, search: _search.text));
    if (id == null) return;
    final l = await _api.levels('subjects', {'exam_id': id}).catchError((_) => <BankLevel>[]);
    if (mounted && _filter.examId == id) setState(() => _subjects = l);
  }

  Future<void> _pickSubject(int? id) async {
    setState(() => _chapters = const []);
    _refilter(BankFilter(examId: _filter.examId, subjectId: id, difficulty: _filter.difficulty, search: _search.text));
    if (id == null) return;
    final l = await _api.levels('chapters', {'subject_id': id}).catchError((_) => <BankLevel>[]);
    if (mounted && _filter.subjectId == id) setState(() => _chapters = l);
  }

  /// The current filters with one changed; the search is always what is in the box now.
  BankFilter _with({Object? chapterId = _keep, Object? difficulty = _keep}) => BankFilter(
        examId: _filter.examId,
        subjectId: _filter.subjectId,
        chapterId: chapterId == _keep ? _filter.chapterId : chapterId as int?,
        difficulty: difficulty == _keep ? _filter.difficulty : difficulty as String?,
        search: _search.text,
      );

  void _autoPick() {
    final qs = _questions ?? const [];
    final want = int.tryParse(_count.text.trim()) ?? 10;
    // Re-picks among this list only; ticks made under other filters stay.
    setState(() => _picked
      ..removeAll([for (final q in qs) q.id])
      ..addAll(autoPick([for (final q in qs) q.id], want)));
    if (qs.length < want) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Only ${qs.length} question(s) match these filters, so all of them are ticked.'),
      ));
    }
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    final r = await _api.addToQuiz(widget.quizId, _picked);
    if (!mounted) return;
    setState(() => _adding = false);
    final messenger = ScaffoldMessenger.of(context);
    if (r.added == 0) {
      messenger.showSnackBar(const SnackBar(content: Text('None could be added. They may already be in this quiz.')));
      return;
    }
    messenger.showSnackBar(SnackBar(
      content: Text(r.failed > 0
          ? '${r.added} added. ${r.failed} skipped (already in this quiz or not available).'
          : '${r.added} question(s) added to the quiz.'),
    ));
    Navigator.of(context).pop(true);
  }

  Widget _dropdown(String hint, int? value, List<BankLevel> items, ValueChanged<int?> onChanged) =>
      DropdownButtonFormField<int?>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: hint,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        items: [
          DropdownMenuItem(value: null, child: Text('All')),
          for (final l in items) DropdownMenuItem(value: l.id, child: Text(l.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final qs = _questions;
    final shownIds = {for (final q in qs ?? const <BankQuestion>[]) q.id};
    final allShownTicked = shownIds.isNotEmpty && _picked.containsAll(shownIds);
    final elsewhere = _picked.difference(shownIds).length;
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Question bank'),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
            onPressed: _picked.isEmpty || _adding ? null : _add,
            child: _adding
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_picked.isEmpty ? 'Tick questions to add' : 'Add ${_picked.length} to the quiz'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (_exams.isNotEmpty) ...[
            _dropdown('Exam', _filter.examId, _exams, _pickExam),
            const SizedBox(height: 10),
          ],
          if (_subjects.isNotEmpty) ...[
            _dropdown('Subject', _filter.subjectId, _subjects, _pickSubject),
            const SizedBox(height: 10),
          ],
          if (_chapters.isNotEmpty) ...[
            _dropdown('Chapter', _filter.chapterId, _chapters, (id) => _refilter(_with(chapterId: id))),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _refilter(_with()),
            decoration: InputDecoration(
              hintText: 'Search questions',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final d in const [null, 'easy', 'medium', 'hard'])
              ChoiceChip(
                label: Text(d == null ? 'Any difficulty' : '${d[0].toUpperCase()}${d.substring(1)}'),
                selected: _filter.difficulty == d,
                onSelected: (_) => _refilter(_with(difficulty: d)),
              ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            const Text('Tick', style: TextStyle(color: _ink)),
            const SizedBox(width: 8),
            SizedBox(
              width: 56,
              child: TextField(
                controller: _count,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('at random', style: TextStyle(color: _ink))),
            TextButton(onPressed: qs == null || qs.isEmpty ? null : _autoPick, child: const Text('Auto-pick')),
          ]),
          if (qs != null && qs.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => allShownTicked ? _picked.removeAll(shownIds) : _picked.addAll(shownIds)),
                child: Text(allShownTicked ? 'Untick these ${qs.length}' : 'Tick all ${qs.length}'),
              ),
            ),
          if (elsewhere > 0)
            Row(children: [
              Expanded(
                child: Text('$elsewhere more ticked under other filters.',
                    style: const TextStyle(fontSize: 12.5, color: _muted)),
              ),
              TextButton(onPressed: () => setState(_picked.clear), child: const Text('Untick everything')),
            ]),
          const SizedBox(height: 4),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ]),
            )
          else if (qs == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (qs.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Text('No published questions match these filters.',
                  textAlign: TextAlign.center, style: TextStyle(color: _muted)),
            )
          else
            for (final q in qs)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
                child: CheckboxListTile(
                  value: _picked.contains(q.id),
                  onChanged: (on) => setState(() => on == true ? _picked.add(q.id) : _picked.remove(q.id)),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: ExamRichText(q.title, style: const TextStyle(fontSize: 14, color: _ink, height: 1.4)),
                  subtitle: Text(
                    [
                      if (q.isLibrary) 'Library',
                      typeLabels[q.type] ?? q.type,
                      ?q.difficulty,
                      '${q.marks == q.marks.truncateToDouble() ? q.marks.toInt() : q.marks} marks',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

const _keep = Object();
