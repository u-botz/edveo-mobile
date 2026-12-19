import 'package:dio/dio.dart';
import 'package:edveo/core/widgets/leave_guard.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_questions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _brand = Color(0xFF4F46E5);
const _muted = Color(0xFF6B7280);

/// New quiz (no [quiz]) or a quiz's settings. A new quiz opens its questions next.
class QuizSettingsScreen extends ConsumerStatefulWidget {
  const QuizSettingsScreen({super.key, this.quiz});

  final EditableQuiz? quiz;

  @override
  ConsumerState<QuizSettingsScreen> createState() => _QuizSettingsScreenState();
}

class _QuizSettingsScreenState extends ConsumerState<QuizSettingsScreen> {
  late final QuizForm _f = widget.quiz == null ? QuizForm() : QuizForm.fromQuiz(widget.quiz!.raw);
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  bool _touched = false; // anything typed or switched: Back asks first

  bool get _creating => widget.quiz == null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();
    setState(() => _saving = true);
    final api = ref.read(quizEditorApiProvider);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      if (_creating) {
        final made = await api.create(_f);
        if (made.sectionFailed) {
          messenger.showSnackBar(const SnackBar(
              content: Text("The quiz's section couldn't be made. Add one on the website before publishing.")));
        }
        nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => QuizQuestionsScreen(quizId: made.id)));
      } else {
        await api.update(widget.quiz!, _f);
        messenger.showSnackBar(const SnackBar(content: Text('Settings saved.')));
        nav.pop(true);
      }
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiMessage(e))));
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentMeProvider);
    // Practice quizzes always; the rest when the institute has them (the server checks too).
    final types = [
      for (final e in quizTypes.entries)
        if (e.key == 'practice_quiz' || (me?.hasModule(e.value.$2) ?? false)) e,
    ];
    final number = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return LeaveGuard(
      dirty: () => _touched && !_saving,
      message: 'Your changes to these settings will be lost.',
      child: Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(_creating ? 'New quiz' : 'Quiz settings'),
      ),
      body: Form(
        key: _formKey,
        onChanged: () => _touched = true,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            TextFormField(
              initialValue: _f.title,
              decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
              maxLength: 255,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Give the quiz a title.' : null,
              onSaved: (v) => _f.title = v ?? '',
            ),
            const SizedBox(height: 8),
            if (_creating)
              DropdownButtonFormField<String>(
                initialValue: types.any((e) => e.key == _f.type) ? _f.type : 'practice_quiz',
                decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                items: [for (final e in types) DropdownMenuItem(value: e.key, child: Text(e.value.$1))],
                onChanged: (v) => setState(() => _f.type = v ?? 'practice_quiz'),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('Type: ${quizTypes[_f.type]?.$1 ?? _f.type} (can\'t be changed)',
                    style: const TextStyle(color: _muted)),
              ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _f.description,
              decoration: const InputDecoration(
                  labelText: 'Instructions for students (optional)', border: OutlineInputBorder()),
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
              onSaved: (v) => _f.description = v ?? '',
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: '${_f.minutes}',
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  decoration: const InputDecoration(
                      labelText: 'Time (minutes)', helperText: '0 = no time limit', border: OutlineInputBorder()),
                  onSaved: (v) => _f.minutes = int.tryParse(v ?? '') ?? 0,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  initialValue: _f.passPercent == null ? '' : _fmt(_f.passPercent!),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: number,
                  decoration: const InputDecoration(
                      labelText: 'Pass mark (%)', helperText: 'Empty = no pass mark', border: OutlineInputBorder()),
                  validator: (v) {
                    final p = double.tryParse(v ?? '');
                    return (v ?? '').isNotEmpty && (p == null || p > 100) ? 'From 0 to 100.' : null;
                  },
                  onSaved: (v) => _f.passPercent = double.tryParse(v ?? ''),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: _f.maxAttempts?.toString() ?? '',
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  decoration: const InputDecoration(
                      labelText: 'Attempts allowed', helperText: 'Empty = unlimited', border: OutlineInputBorder()),
                  validator: (v) => (v ?? '').isNotEmpty && (int.tryParse(v!) ?? 0) < 1 ? 'At least 1.' : null,
                  onSaved: (v) => _f.maxAttempts = int.tryParse(v ?? ''),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _f.mockOrPyq
                    ? TextFormField(
                        initialValue: _f.negative == null ? '' : _fmt(_f.negative!),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: number,
                        decoration: const InputDecoration(
                            labelText: 'Minus per wrong answer',
                            helperText: 'Empty = none',
                            border: OutlineInputBorder()),
                        onSaved: (v) => _f.negative = double.tryParse(v ?? ''),
                      )
                    : const SizedBox.shrink(),
              ),
            ]),
            const SizedBox(height: 8),
            if (_f.written) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Students upload one answer sheet'),
                subtitle: const Text('They write on paper and send photos of the pages, instead of answering each question.'),
                value: _f.answerSheet,
                onChanged: (v) => setState(() {
                  _f.answerSheet = v;
                  _touched = true;
                }),
              ),
              if (_f.answerSheet)
                TextFormField(
                  initialValue: '${_f.uploadMinutes}',
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  decoration: const InputDecoration(
                      labelText: 'Extra minutes to upload pages', border: OutlineInputBorder()),
                  validator: (v) => (int.tryParse(v ?? '') ?? 0) > 180 ? 'At most 180.' : null,
                  onSaved: (v) => _f.uploadMinutes = int.tryParse(v ?? '') ?? 0,
                ),
            ] else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Exam-hall (CBT) screen'),
                subtitle: Text(_f.mockOrPyq
                    ? 'Mock tests and previous-year papers always use it.'
                    : 'Section tabs, question palette and NTA buttons.'),
                value: _f.cbt || _f.mockOrPyq,
                onChanged: _f.mockOrPyq
                    ? null
                    : (v) => setState(() {
                          _f.cbt = v;
                          _touched = true;
                        }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Shuffle question order'),
                value: _f.shuffle,
                onChanged: (v) => setState(() {
                  _f.shuffle = v;
                  _touched = true;
                }),
              ),
            ],
            const SizedBox(height: 8),
            const Text('Course, schedule, sections and certificates are set on the website.',
                style: TextStyle(fontSize: 12.5, color: _muted)),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : (_creating ? 'Create and add questions' : 'Save settings')),
            ),
          ],
        ),
      ),
    ));
  }
}

String _fmt(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';
