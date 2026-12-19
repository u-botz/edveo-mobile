import 'package:edveo/features/student/exams/presentation/exam_rich_text.dart';
import 'package:flutter/material.dart';

/// Text with LaTeX ($…$, \(…\)) or HTML markup — the website's question format.
bool hasMarkup(String s) => RegExp(r'\$|\\\(|\\\[|<[a-zA-Z/][^>]*>').hasMatch(s);

/// A question or option field that never shows formula code by default: plain text is typed as
/// usual; once it holds formulas or formatting it is drawn, and the code opens only behind the
/// LaTeX button (the user's rule, as the website's question editor does).
class FormulaField extends StatefulWidget {
  const FormulaField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.minLines = 1,
    this.maxLines = 6,
    this.dense = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final int minLines;
  final int maxLines;
  final bool dense;

  @override
  State<FormulaField> createState() => _FormulaFieldState();
}

class _FormulaFieldState extends State<FormulaField> {
  late final TextEditingController _text = TextEditingController(text: widget.value);
  final FocusNode _focus = FocusNode();
  late bool _editing = !hasMarkup(widget.value);

  @override
  void initState() {
    super.initState();
    // Leaving the field: formulas typed into it are drawn again.
    _focus.addListener(() {
      if (!_focus.hasFocus && hasMarkup(_text.text) && mounted) setState(() => _editing = false);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _openCode() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return TextField(
        controller: _text,
        focusNode: _focus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: hasMarkup(_text.text) ? 'Formulas are drawn when you leave the field.' : null,
          border: const OutlineInputBorder(),
          isDense: widget.dense,
        ),
      );
    }
    return InputDecorator(
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
        isDense: widget.dense,
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ExamRichText(_text.text, style: const TextStyle(fontSize: 15, color: Color(0xFF111827), height: 1.4)),
        ),
        TextButton(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: _openCode,
          child: const Text('LaTeX'),
        ),
      ]),
    );
  }
}
