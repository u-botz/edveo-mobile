import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/ai_questions_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/ai_questions_screen.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/bank_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/bank_picker_screen.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/formula_field.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/picture_slot.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _brand = Color(0xFF4F46E5);
const _green = Color(0xFF16A34A);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _red = Color(0xFFDC2626);

String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';

/// A quiz's questions: add, edit, delete and drag to reorder; settings from the app bar.
class QuizQuestionsScreen extends ConsumerStatefulWidget {
  const QuizQuestionsScreen({super.key, required this.quizId});

  final int quizId;

  @override
  ConsumerState<QuizQuestionsScreen> createState() => _QuizQuestionsScreenState();
}

class _QuizQuestionsScreenState extends ConsumerState<QuizQuestionsScreen> {
  /// The order on screen while a reorder is on its way.
  List<EditQuestion>? _order;

  void _reload() {
    _order = null;
    ref.invalidate(editableQuizProvider(widget.quizId));
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(EditableQuiz quiz, {EditQuestion? question}) async {
    if (question != null && !question.editable) {
      _say('${typeLabels[question.type] ?? 'This'} questions are edited on the website.');
      return;
    }
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => QuestionEditorScreen(
        quizId: quiz.id,
        question: question,
        // New questions go into the first section, as on the website.
        sectionKey: quiz.sections.isEmpty ? null : quiz.sections.first.key,
        nextSortOrder: quiz.questions.length + 1,
      ),
    ));
    if (changed == true) _reload();
  }

  Future<void> _delete(EditableQuiz quiz, EditQuestion q) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this question?'),
        content: const Text('Answers students already gave to it stay in their results.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(quizEditorApiProvider).deleteQuestion(quiz.id, q.id!);
      _reload();
    } on DioException catch (e) {
      _say(apiMessage(e));
    }
  }

  Future<void> _move(EditableQuiz quiz, List<EditQuestion> list, int from, int to) async {
    final next = [...list];
    // onReorderItem already gives the index after the item is taken out.
    next.insert(to, next.removeAt(from));
    setState(() => _order = next);
    try {
      await ref.read(quizEditorApiProvider).reorder(quiz.id, next);
    } on DioException catch (e) {
      _say(apiMessage(e));
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(editableQuizProvider(widget.quizId));
    final quiz = async.valueOrNull;
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(quiz?.title ?? 'Questions', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (quiz != null && canUseAi(ref.watch(currentMeProvider), quiz.status))
            IconButton(
              tooltip: 'Questions with AI',
              icon: const Icon(Icons.auto_awesome_outlined),
              onPressed: () async {
                final added = await Navigator.of(context)
                    .push<bool>(MaterialPageRoute(builder: (_) => AiQuestionsScreen(quizId: quiz.id)));
                if (added == true) _reload();
              },
            ),
          if (quiz != null && canUseBank(ref.watch(currentMeProvider), quiz.status))
            IconButton(
              tooltip: 'Add from question bank',
              icon: const Icon(Icons.library_add_outlined),
              onPressed: () async {
                final added = await Navigator.of(context)
                    .push<bool>(MaterialPageRoute(builder: (_) => BankPickerScreen(quizId: quiz.id)));
                if (added == true) _reload();
              },
            ),
          if (quiz != null)
            IconButton(
              tooltip: 'Quiz settings',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () async {
                final saved = await Navigator.of(context)
                    .push<bool>(MaterialPageRoute(builder: (_) => QuizSettingsScreen(quiz: quiz)));
                if (saved == true) _reload();
              },
            ),
        ],
      ),
      floatingActionButton: quiz == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: _brand,
              foregroundColor: Colors.white,
              onPressed: () => _open(quiz),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add question'),
            ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _reload, child: const Text('Try again')),
            ]),
          ),
        ),
        data: (quiz) {
          final list = _order ?? quiz.questions;
          return RefreshIndicator(
            onRefresh: () => ref.refresh(editableQuizProvider(widget.quizId).future).then((_) {}, onError: (_) {}),
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              buildDefaultDragHandles: false,
              header: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  list.isEmpty
                      ? 'No questions yet. Tap Add question.'
                      : '${list.length} question${list.length == 1 ? '' : 's'} · ${_n(quiz.totalMarks)} marks'
                          '${list.length > 1 ? ' · hold ≡ to reorder' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: _muted),
                ),
              ),
              itemCount: list.length,
              onReorderItem: (from, to) => _move(quiz, list, from, to),
              itemBuilder: (_, i) {
                final q = list[i];
                return Card(
                  key: ValueKey(q.id),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape:
                      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _open(quiz, question: q),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.drag_handle_rounded, color: _muted),
                          ),
                        ),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              'Q${i + 1} · ${typeLabels[q.type] ?? q.type} · ${_n(q.marks)} mark${q.marks == 1 ? '' : 's'}'
                              '${q.editable ? '' : ' · edit on website'}',
                              style: const TextStyle(fontSize: 12, color: _muted, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            ExamRichText(q.title, style: const TextStyle(fontSize: 14, color: _ink, height: 1.4)),
                          ]),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Question actions',
                          onSelected: (_) => _delete(quiz, q),
                          itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete'))],
                        ),
                      ]),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

// ── One question ────────────────────────────────────────────────────────────

class QuestionEditorScreen extends ConsumerStatefulWidget {
  const QuestionEditorScreen({
    super.key,
    required this.quizId,
    this.question,
    this.sectionKey,
    required this.nextSortOrder,
  });

  final int quizId;

  /// Null for a new question.
  final EditQuestion? question;
  final String? sectionKey;
  final int nextSortOrder;

  @override
  ConsumerState<QuestionEditorScreen> createState() => _QuestionEditorScreenState();
}

class _QuestionEditorScreenState extends ConsumerState<QuestionEditorScreen> {
  late EditQuestion _q = widget.question ?? EditQuestion();

  /// What would be sent as it stood when opened (or last saved): leaving with anything else asks first.
  late String _clean;
  String _snapshot() => jsonEncode(_q.body(sectionKey: widget.sectionKey));

  @override
  void initState() {
    super.initState();
    _clean = _snapshot();
  }

  /// Bumped to rebuild the fields from scratch after "Save and add another".
  int _form = 0;
  int _added = 0;
  bool _saving = false;
  String? _error;

  bool get _new => widget.question == null;

  Future<void> _save({bool another = false}) async {
    final problem = _q.problem();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(quizEditorApiProvider).saveQuestion(widget.quizId, _q,
          sectionKey: widget.sectionKey, sortOrder: widget.nextSortOrder + _added);
      if (!mounted) return;
      if (another) {
        // Same type and marks for the next one, as on the website.
        setState(() {
          _added++;
          _q = EditQuestion(marks: _q.marks)..setType(_q.type);
          _clean = _snapshot();
          _form++;
          _saving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Question added.')));
      } else {
        Navigator.of(context).pop(true);
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.response == null ? "Couldn't save — no internet." : apiMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    return PopScope(
      // Questions added with "Save and add another" still refresh the list on the way back.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_snapshot() != _clean) {
          final leave = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Leave without saving?'),
              content: const Text('Your changes to this question, pictures included, will be lost.'),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep editing')),
                TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Leave')),
              ],
            ),
          );
          if (leave != true || !context.mounted) return;
        }
        Navigator.of(context).pop(_added > 0);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF9FAFB),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: Text(_new ? (_added > 0 ? 'Question ${widget.nextSortOrder + _added}' : 'New question') : 'Edit question'),
        ),
        body: ListView(
          key: ValueKey(_form),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final e in typeLabels.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: q.type == e.key,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => q.setType(e.key)),
                ),
            ]),
            const SizedBox(height: 16),
            FormulaField(label: 'Question', value: q.title, minLines: 3, onChanged: (v) => q.title = v),
            PictureSlot(
              quizId: widget.quizId,
              url: q.imageUrl,
              label: 'Add a picture to the question',
              onChanged: (url) => setState(() => q.imageUrl = url),
            ),
            if (J.strOrNull(q.raw['figure_svg']) != null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('This question has a drawn figure; it is kept. Change it on the website.',
                    style: TextStyle(fontSize: 12.5, color: _muted)),
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: 140,
              child: TextFormField(
                initialValue: _n(q.marks),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'Marks', border: OutlineInputBorder()),
                onChanged: (v) => q.marks = double.tryParse(v) ?? 0,
              ),
            ),
            const SizedBox(height: 20),
            ...switch (q.type) {
              'multiple' => _options(q),
              'fill_in_blank' => _accepted(q),
              'match_following' => _pairs(q),
              'numerical' => [
                  TextFormField(
                    initialValue: q.answer == null ? '' : _n(q.answer!),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]'))],
                    decoration: const InputDecoration(labelText: 'Right answer (number)', border: OutlineInputBorder()),
                    onChanged: (v) => q.answer = double.tryParse(v),
                  ),
                ],
              _ => [
                  Text(
                    J.list(q.raw['marking_points']).isEmpty
                        ? 'Students write the answer and a teacher marks it. Add an answer checklist on the website for AI marking.'
                        : 'Students write the answer and a teacher marks it. Its answer checklist '
                            '(${J.list(q.raw['marking_points']).length} points) is kept; edit it on the website.',
                    style: const TextStyle(fontSize: 13, color: _muted),
                  ),
                ],
            },
            const SizedBox(height: 20),
            FormulaField(
              label: 'Explanation shown after the test (optional)',
              value: q.explanation,
              minLines: 2,
              onChanged: (v) => q.explanation = v,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: _red)),
              ),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
              onPressed: _saving ? null : () => _save(),
              child: Text(_saving ? 'Saving…' : 'Save question'),
            ),
            if (_new) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : () => _save(another: true),
                child: const Text('Save and add another'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Fill in the blank: every answer listed is accepted (case is ignored), up to 6 as on the website.
  List<Widget> _accepted(EditQuestion q) => [
        const Text('Accepted answers', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 4),
        const Text('Show the blank as ____ in the question. Any answer listed here is marked right; capitals don\'t matter.',
            style: TextStyle(fontSize: 12.5, color: _muted)),
        const SizedBox(height: 8),
        for (final (i, o) in q.options.indexed)
          Padding(
            key: ObjectKey(o),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: FormulaField(
                  label: 'Accepted answer ${i + 1}',
                  value: o.title,
                  dense: true,
                  maxLines: 2,
                  onChanged: (v) => o.title = v,
                ),
              ),
              if (q.options.length > 1)
                IconButton(
                  tooltip: 'Remove answer',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => setState(() => q.options.removeAt(i)),
                ),
            ]),
          ),
        if (q.options.length < 6)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => q.options.add(EditOption(correct: true))),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add another accepted answer'),
            ),
          ),
      ];

  /// Match the following: each row is a left item and its right match; students see the right side shuffled.
  List<Widget> _pairs(EditQuestion q) => [
        const Text('Pairs — write each item next to its match', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 8),
        for (final (i, p) in q.pairs.indexed)
          Container(
            key: ObjectKey(p),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: _line),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(children: [
                  FormulaField(
                    label: 'Left ${i + 1}',
                    value: p.left,
                    dense: true,
                    maxLines: 2,
                    onChanged: (v) => p.left = v,
                  ),
                  PictureSlot(
                    quizId: widget.quizId,
                    url: p.leftImageUrl,
                    onChanged: (url) => setState(() => p.leftImageUrl = url),
                  ),
                  const SizedBox(height: 8),
                  FormulaField(
                    label: 'Its match',
                    value: p.right,
                    dense: true,
                    maxLines: 2,
                    onChanged: (v) => p.right = v,
                  ),
                  PictureSlot(
                    quizId: widget.quizId,
                    url: p.rightImageUrl,
                    onChanged: (url) => setState(() => p.rightImageUrl = url),
                  ),
                ]),
              ),
              if (q.pairs.length > 2)
                IconButton(
                  tooltip: 'Remove pair',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => setState(() => q.pairs.removeAt(i)),
                ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => q.pairs.add(EditPair())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add pair'),
          ),
        ),
      ];

  /// Options with a tick for each right one (several right answers make it multi-select).
  List<Widget> _options(EditQuestion q) => [
        const Text('Options — tick every right answer', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 8),
        for (final (i, o) in q.options.indexed)
          Padding(
            key: ObjectKey(o),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(
                value: o.correct,
                activeColor: _green,
                onChanged: (v) => setState(() => o.correct = v ?? false),
              ),
              Expanded(
                child: Column(children: [
                  FormulaField(
                    label: 'Option ${String.fromCharCode(65 + i)}',
                    value: o.title,
                    dense: true,
                    maxLines: 3,
                    onChanged: (v) => o.title = v,
                  ),
                  PictureSlot(
                    quizId: widget.quizId,
                    url: o.imageUrl,
                    onChanged: (url) => setState(() => o.imageUrl = url),
                  ),
                ]),
              ),
              if (q.options.length > 2)
                IconButton(
                  tooltip: 'Remove option',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => setState(() => q.options.removeAt(i)),
                ),
            ]),
          ),
        if (q.options.length < 6)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => q.options.add(EditOption())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add option'),
            ),
          ),
      ];
}
