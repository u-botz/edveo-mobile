import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../exams/presentation/exam_rich_text.dart';
import 'practice_data.dart';

const practiceGreen = Color(0xFF15803D);
const practiceRed = Color(0xFFDC2626);
const practiceAmber = Color(0xFFB45309);
const practiceGrey = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);

const practiceTitle = TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: workspaceInk);
const practiceBody = TextStyle(fontSize: 14.5, height: 1.45, color: workspaceInk);
const practiceBold = TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: workspaceInk);
const practiceSmall = TextStyle(fontSize: 12.5, height: 1.4, color: practiceGrey);

/// One chapter, one question at a time, for as long as the student likes: answer, see at once
/// whether it was right (and why), then the next. With [mistakes], only the ones last got wrong.
class PracticeSessionScreen extends ConsumerStatefulWidget {
  const PracticeSessionScreen({
    super.key,
    required this.chapter,
    this.mistakes = false,
    this.saved = false,
    this.topic,
    this.filter = const PracticeFilter(),
  });

  final PracticeChapter chapter;
  final bool mistakes;

  /// Only the questions the student saved to study.
  final bool saved;

  /// One topic of the chapter; null is the whole chapter.
  final PracticeTopic? topic;

  /// Previous-year questions only, or one difficulty: chosen above the chapter list.
  final PracticeFilter filter;

  @override
  ConsumerState<PracticeSessionScreen> createState() => _PracticeSessionScreenState();
}

/// A question seen this sitting, with what the student did on it, so Previous can go back to it.
class _Seen {
  _Seen(this.question) : saved = question.saved;

  final PracticeQuestion question;
  bool saved;
  final Set<int> chosen = {};
  String number = '';
  PracticeCheck? check;
  bool dontKnow = false;
}

class _PracticeSessionScreenState extends ConsumerState<PracticeSessionScreen> {
  late PracticeProgress _progress = widget.chapter.progress;
  bool _loading = true;
  bool _done = false;
  String? _error;

  /// This sitting's questions in order, and which one is on screen.
  final List<_Seen> _seen = [];
  int _at = -1;

  /// Null while the "nothing left" note or a load error is showing.
  _Seen? get _current => !_done && _error == null && _at >= 0 && _at < _seen.length ? _seen[_at] : null;
  PracticeQuestion? get _question => _current?.question;
  Set<int> get _chosen => _current?.chosen ?? {};
  PracticeCheck? get _check => _current?.check;

  final _number = TextEditingController();
  bool _checking = false;

  /// Questions shown lately, so the next one is a different one.
  final List<int> _recent = [];

  /// This sitting's tally.
  int _answered = 0;
  int _right = 0;

  PracticeApi get _api => ref.read(practiceApiProvider);

  @override
  void initState() {
    super.initState();
    _next();
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  /// Show the seen question at [i], with what was picked or typed on it.
  void _go(int i) {
    _current?.number = _number.text;
    setState(() {
      _at = i;
      _done = false;
      _error = null;
      _number.text = _seen[i].number;
    });
  }

  void _previous() {
    if (_current == null) return _go(_seen.length - 1); // from the note or the error
    if (_at > 0) _go(_at - 1);
  }

  /// Forward through questions already seen, then a new one. Unanswered = skipped.
  void _forward() => _at < _seen.length - 1 ? _go(_at + 1) : _next();

  Future<void> _next() async {
    _current?.number = _number.text;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _api.next(
        widget.chapter.id,
        mistakes: widget.mistakes,
        skip: List.of(_recent),
        filter: widget.filter,
        topicId: widget.topic?.id,
        saved: widget.saved,
      );
      if (!mounted) return;
      setState(() {
        if (r.question != null) {
          // Served again (small chapter, saved, mistakes): one entry per question, the latest try.
          _seen
            ..removeWhere((s) => s.question.id == r.question!.id)
            ..add(_Seen(r.question!));
          _at = _seen.length - 1;
        }
        _progress = r.progress;
        _done = r.question == null;
        _number.clear();
        _loading = false;
      });
      final id = r.question?.id;
      if (id != null) {
        _recent
          ..remove(id)
          ..add(id);
        if (_recent.length > 20) _recent.removeAt(0);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyError(e);
          _loading = false;
        });
      }
    }
  }

  /// [dontKnow]: "I don't know" — shows the answer and puts the question in Redo mistakes.
  Future<void> _submit({bool dontKnow = false}) async {
    final seen = _current;
    final q = seen?.question;
    if (seen == null || q == null || _checking) return;
    final value = q.numerical ? double.tryParse(_number.text.trim()) : null;
    if (!dontKnow && (q.numerical ? value == null : _chosen.isEmpty)) return;
    setState(() => _checking = true);
    try {
      final check = dontKnow
          ? await _api.answer(q.id, dontKnow: true)
          : await _api.answer(q.id, optionIds: q.numerical ? null : _chosen.toList(), value: value);
      if (!mounted) return;
      setState(() {
        if (dontKnow) {
          // Nothing picked or typed stays on screen, so it doesn't look like the answer given.
          seen.chosen.clear();
          if (identical(seen, _current)) _number.clear();
        }
        seen
          ..check = check
          ..dontKnow = dontKnow;
        _progress = check.progress;
        _answered++;
        if (check.correct) _right++;
      });
    } catch (e) {
      if (mounted) showWorkspaceError(context, e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _toggleSaved() async {
    final seen = _current;
    if (seen == null) return;
    final saved = !seen.saved;
    setState(() => seen.saved = saved);
    try {
      await _api.setSaved(seen.question.id, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => seen.saved = !saved);
      showWorkspaceError(context, e);
    }
  }

  /// Leaving after answering: how the sitting went, before going back.
  Future<void> _leave() async {
    final right = _seen.where((s) => s.check?.correct ?? false).length;
    final dontKnow = _seen.where((s) => s.dontKnow).length;
    final wrong = _seen.where((s) => s.check != null && !s.check!.correct && !s.dontKnow).length;
    // Unanswered ones count as skipped, except the one on screen the student never got to.
    final cur = _current;
    final skipped =
        _seen.where((s) => s.check == null).length -
        (cur != null && cur.check == null && _at == _seen.length - 1 ? 1 : 0);
    // Saved during this sitting, not the ones already saved before it.
    final saved = _seen.where((s) => s.saved && !s.question.saved).length;
    final go = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('This sitting', style: practiceTitle),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _Stat('Right', right, practiceGreen),
                  _Stat('Wrong', wrong, practiceRed),
                  _Stat("Didn't know", dontKnow, practiceAmber),
                  _Stat('Skipped', skipped, practiceGrey),
                  if (saved > 0) _Stat('Saved', saved, workspaceBlue),
                ],
              ),
              const SizedBox(height: 18),
              if (wrong + dontKnow > 0 && !widget.mistakes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(sheet, 'mistakes'),
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('Redo mistakes now'),
                  ),
                ),
              FilledButton(onPressed: () => Navigator.pop(sheet, 'done'), child: const Text('Done')),
              TextButton(onPressed: () => Navigator.pop(sheet), child: const Text('Keep practising')),
            ],
          ),
        ),
      ),
    );
    // 'mistakes' tells the chapter list to open Redo mistakes next.
    if (mounted && go != null) Navigator.of(context).pop(go == 'mistakes');
  }

  void _pick(PracticeQuestion q, int optionId) {
    if (_check != null) return;
    setState(() {
      if (q.multipleCorrect) {
        _chosen.contains(optionId) ? _chosen.remove(optionId) : _chosen.add(optionId);
      } else {
        _chosen
          ..clear()
          ..add(optionId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final seen = _current;
    return PopScope(
      canPop: _answered == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: Text(
            widget.mistakes
                ? 'Redo mistakes'
                : widget.saved
                ? 'Saved · ${widget.chapter.name}'
                : (widget.topic?.name ?? widget.chapter.name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (seen != null && !_loading)
              IconButton(
                tooltip: seen.saved ? 'Remove from saved' : 'Save to study later',
                onPressed: _toggleSaved,
                icon: Icon(seen.saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              _Tally(
                progress: _progress,
                answered: _answered,
                right: _right,
                // A topic or the saved ones: the chapter bar would mislead.
                note: widget.topic != null
                    ? '${widget.topic!.name} · ${widget.topic!.questions} questions'
                    : (widget.saved ? 'Your saved questions' : null),
              ),
              Expanded(child: _body()),
              if (!_loading && (_question != null || _seen.isNotEmpty)) _actions(_question),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return WorkspaceEmpty(
        icon: Icons.wifi_off_rounded,
        title: "Couldn't load a question",
        message: _error!,
        action: 'Try again',
        onAction: _next,
      );
    }
    if (_done) {
      final part = widget.topic != null ? 'topic' : 'chapter';
      return WorkspaceEmpty(
        icon: Icons.emoji_events_outlined,
        title: widget.mistakes
            ? 'No mistakes left'
            : widget.saved
            ? 'No saved questions left'
            : (widget.filter.any ? 'No questions match' : 'Nothing to practise here yet'),
        message: widget.mistakes
            ? 'Every question you got wrong in this chapter is now right. Well done!'
            : widget.saved
            ? 'Save a question with the bookmark at the top to study it later.'
            : (widget.filter.any
                  ? 'This $part has no ${widget.filter.describe} questions. Go back and change the filter.'
                  : 'This $part has no practice questions right now.'),
      );
    }
    final q = _question!;
    final check = _check;
    return ListView(
      // Keyed by question: a new one starts at the top.
      key: ValueKey(q.id),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (q.pastPapers.isNotEmpty || q.difficulty != null)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in q.pastPapers) _Tag(p, color: practiceAmber),
              if (q.difficulty != null)
                _Tag(q.difficulty![0].toUpperCase() + q.difficulty!.substring(1), color: practiceGrey),
            ],
          ),
        const SizedBox(height: 10),
        ExamRichText(q.title, style: practiceBody),
        if (q.imageUrl != null) ExamImage(q.imageUrl!),
        const SizedBox(height: 16),
        if (q.numerical)
          TextField(
            controller: _number,
            enabled: check == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: workspaceInput('Your answer'),
            onChanged: (_) => setState(() {}),
          )
        else ...[
          if (q.multipleCorrect)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('More than one answer is right — pick all of them.', style: practiceSmall),
            ),
          for (final (i, o) in q.options.indexed)
            _OptionTile(
              letter: String.fromCharCode(65 + i),
              option: o,
              chosen: _chosen.contains(o.id),
              multiple: q.multipleCorrect,
              // After checking: the right ones green, a wrong pick red.
              state: check == null
                  ? null
                  : check.correctOptionIds.contains(o.id)
                  ? true
                  : (_chosen.contains(o.id) ? false : null),
              onTap: () => _pick(q, o.id),
            ),
        ],
        if (check != null) ...[
          const SizedBox(height: 14),
          _Verdict(check: check, numerical: q.numerical, dontKnow: _current!.dontKnow),
        ],
      ],
    );
  }

  /// Previous · Check answer / Next · Skip, and "I don't know" while unanswered. [q] null: the
  /// "nothing left" note is showing, and only Previous applies.
  Widget _actions(PracticeQuestion? q) {
    final ready = q != null && (q.numerical ? double.tryParse(_number.text.trim()) != null : _chosen.isNotEmpty);
    final open = q != null && _check == null;
    final canGoBack = _current == null ? _seen.isNotEmpty : _at > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (open)
            TextButton.icon(
              onPressed: _checking ? null : () => _submit(dontKnow: true),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text("I don't know — show answer"),
            ),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Previous question',
                onPressed: canGoBack && !_checking ? _previous : null,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: q == null
                    ? const SizedBox.shrink()
                    : open
                    ? FilledButton(
                        onPressed: ready && !_checking ? _submit : null,
                        child: Text(_checking ? 'Checking…' : 'Check answer'),
                      )
                    : FilledButton.icon(
                        onPressed: _forward,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: const Text('Next question'),
                      ),
              ),
              if (open) ...[
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _checking ? null : _forward, child: const Text('Skip')),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Chapter progress, and how this sitting is going.
class _Tally extends StatelessWidget {
  const _Tally({required this.progress, required this.answered, required this.right, this.note});

  final PracticeProgress progress;
  final int answered;
  final int right;

  /// Shown instead of the chapter bar when practising part of the chapter.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final sitting = answered > 0 ? ' · this sitting $right/$answered right' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (note == null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: progress.covered, minHeight: 6, color: workspaceBlue),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            note != null ? '$note$sitting' : '${progress.answered} of ${progress.questions} in this chapter tried$sitting',
            style: practiceSmall,
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.letter,
    required this.option,
    required this.chosen,
    required this.multiple,
    required this.state,
    required this.onTap,
  });

  final String letter;
  final PracticeOption option;
  final bool chosen;
  final bool multiple;

  /// null before checking (or an untouched wrong option), true right, false a wrong pick.
  final bool? state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      true => practiceGreen,
      false => practiceRed,
      null => chosen ? workspaceBlue : _line,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: color.withValues(alpha: state != null || chosen ? 0.08 : 0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color, width: state != null || chosen ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: multiple ? (chosen ? 'ticked' : 'not ticked') : (chosen ? 'selected' : null),
                  child: CircleAvatar(
                    radius: 13,
                    backgroundColor: color.withValues(alpha: 0.15),
                    child: Text(letter, style: practiceBold.copyWith(fontSize: 12.5)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExamRichText(option.title, style: practiceBody),
                      if (option.imageUrl != null) ExamImage(option.imageUrl!, maxHeight: 160),
                    ],
                  ),
                ),
                if (state == true)
                  const Icon(Icons.check_circle_rounded, color: practiceGreen, size: 20, semanticLabel: 'right answer'),
                if (state == false)
                  const Icon(Icons.cancel_rounded, color: practiceRed, size: 20, semanticLabel: 'wrong answer'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Verdict extends StatelessWidget {
  const _Verdict({required this.check, required this.numerical, this.dontKnow = false});

  final PracticeCheck check;
  final bool numerical;
  final bool dontKnow;

  @override
  Widget build(BuildContext context) {
    final color = check.correct ? practiceGreen : (dontKnow ? practiceAmber : practiceRed);
    final value = check.correctValue;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            check.correct ? 'Correct!' : (dontKnow ? 'Study this one' : 'Not quite'),
            style: practiceBold.copyWith(color: color),
          ),
          if (dontKnow) ...[
            const SizedBox(height: 4),
            const Text('Added to Redo mistakes so it comes back later.', style: practiceBody),
          ],
          if (numerical && !check.correct && value != null) ...[
            const SizedBox(height: 4),
            Text('The answer is ${value == value.truncateToDouble() ? value.toInt() : value}.', style: practiceBody),
          ],
          if (check.explanation != null && check.explanation!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Explanation', style: practiceBold),
            const SizedBox(height: 4),
            ExamRichText(check.explanation!, style: practiceBody),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
    child: Column(
      children: [
        Text('$value', style: practiceTitle.copyWith(color: color)),
        Text(label, style: practiceSmall),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );
}
