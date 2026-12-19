import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

// Copied from edufill-app/lib/features/tests/exam_rich_text.dart (colours inlined).

const _line = Color(0xFFE5E7EB);
const _page = Color(0xFFF9FAFB);

/// `$...$` maths inside text, as the web finds it (`frontend/shared/ui/quiz-rich-content.tsx`).
final _inlineMath = RegExp(r'\$([^$]+?)\$');

/// Question, option, passage and explanation text as the website shows it: the question editor's
/// HTML (bold, italics, lists, tables, superscript/subscript, pictures) with `$...$` drawn as
/// maths. A formula that can't be read stays as typed, as on the web.
class ExamRichText extends StatelessWidget {
  const ExamRichText(this.raw, {super.key, this.style});

  final String raw;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    if (!raw.trimLeft().startsWith('<')) {
      return Text.rich(TextSpan(children: mathSpans(raw, base)), style: base);
    }
    final b = _Blocks(base)..walkAll(html.parseFragment(raw).nodes, base);
    final blocks = b.finish();
    if (blocks.length == 1) return blocks.single;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: blocks);
  }

  /// [text] as spans, each `$...$` a maths widget.
  static List<InlineSpan> mathSpans(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _inlineMath.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start), style: style));
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Math.tex(
          m[1]!.trim(),
          textStyle: style,
          mathStyle: MathStyle.text,
          onErrorFallback: (_) => Text(m[0]!, style: style),
        ),
      ));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last), style: style));
    return spans;
  }
}

/// Plain words of [raw] (tags dropped, entities decoded) — for short previews such as answers.
String examPlainText(String raw) {
  if (!raw.trimLeft().startsWith('<')) return raw.trim();
  final doc = html.parseFragment(raw.replaceAll(RegExp(r'<br\s*/?>|</p>|</li>|</div>', caseSensitive: false), '\n'));
  return (doc.text ?? '').replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n+'), '\n').trim();
}

/// Turns HTML nodes into a list of block widgets, collecting inline content into paragraphs.
class _Blocks {
  _Blocks(this.base);

  final TextStyle base;
  final List<Widget> _out = [];
  List<InlineSpan> _lineSpans = [];

  List<Widget> finish() {
    _flush();
    return _out;
  }

  void _flush() {
    // A paragraph of only spaces (between block tags) is not worth a row.
    final blank = _lineSpans
        .every((s) => s is TextSpan && (s.text ?? '').trim().isEmpty && (s.children?.isEmpty ?? true));
    if (_lineSpans.isNotEmpty && !blank) _out.add(Text.rich(TextSpan(children: _lineSpans)));
    _lineSpans = [];
  }

  void _block(Widget w) {
    _flush();
    _out.add(w);
  }

  void walkAll(List<dom.Node> nodes, TextStyle s) {
    for (final n in nodes) {
      walk(n, s);
    }
  }

  /// The inline spans [nodes] make, without touching the current paragraph.
  List<InlineSpan> _inlineOf(List<dom.Node> nodes, TextStyle s) {
    final saved = _lineSpans;
    _lineSpans = [];
    walkAll(nodes, s);
    final spans = _lineSpans;
    _lineSpans = saved;
    return spans;
  }

  /// [nodes] as their own block list (a table cell, a quote).
  List<Widget> _sub(List<dom.Node> nodes, TextStyle s) => (_Blocks(base)..walkAll(nodes, s)).finish();

  void walk(dom.Node n, TextStyle s) {
    if (n is dom.Text) {
      final text = n.text.replaceAll(RegExp(r'\s+'), ' ');
      if (text.isNotEmpty) _lineSpans.addAll(ExamRichText.mathSpans(text, s));
      return;
    }
    if (n is! dom.Element) return;
    final kids = n.nodes;
    switch (n.localName) {
      case 'br':
        _lineSpans.add(const TextSpan(text: '\n'));
      case 'p' || 'div' || 'section':
        _flush();
        walkAll(kids, s);
        _flush();
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _flush();
        walkAll(kids, s.copyWith(fontWeight: FontWeight.w800, fontSize: (s.fontSize ?? 14) * 1.15));
        _flush();
      case 'ul' || 'ol':
        _flush();
        var i = 0;
        for (final li in n.children.where((c) => c.localName == 'li')) {
          i++;
          final spans = _inlineOf(li.nodes, s);
          _out.add(Padding(
            padding: const EdgeInsets.only(left: 8, top: 2),
            child: Text.rich(TextSpan(children: [TextSpan(text: n.localName == 'ol' ? '$i. ' : '•  ', style: s), ...spans])),
          ));
        }
      case 'blockquote':
        _block(Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.only(left: 10),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: _line, width: 3))),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: _sub(kids, s.copyWith(fontStyle: FontStyle.italic))),
        ));
      case 'hr':
        _block(const Divider());
      case 'table':
        _block(_table(n, s));
      case 'img':
        final src = n.attributes['src'];
        if (src != null && src.startsWith('http')) {
          _lineSpans.add(WidgetSpan(child: ExamImage(src)));
        }
      case 'strong' || 'b':
        walkAll(kids, s.copyWith(fontWeight: FontWeight.w800));
      case 'em' || 'i':
        walkAll(kids, s.copyWith(fontStyle: FontStyle.italic));
      case 'u':
        walkAll(kids, s.copyWith(decoration: TextDecoration.underline));
      case 's' || 'strike' || 'del':
        walkAll(kids, s.copyWith(decoration: TextDecoration.lineThrough));
      case 'code':
        walkAll(kids, s.copyWith(fontFamily: 'monospace', backgroundColor: _page));
      case 'sup' || 'sub':
        // Raised or lowered, smaller — H₂O, x², 10⁻³ written with the editor's buttons.
        final small = s.copyWith(fontSize: (s.fontSize ?? 14) * 0.72);
        _lineSpans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Transform.translate(
            offset: Offset(0, (s.fontSize ?? 14) * (n.localName == 'sup' ? -0.35 : 0.3)),
            child: Text.rich(TextSpan(children: _inlineOf(kids, small))),
          ),
        ));
      default:
        walkAll(kids, s);
    }
  }

  /// A table scrolls sideways in its own box on a narrow phone, as on the web.
  Widget _table(dom.Element table, TextStyle s) {
    final rows = table.querySelectorAll('tr');
    final width = rows.fold<int>(0, (m, r) => r.children.length > m ? r.children.length : m);
    if (width == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: _line),
          children: [
            for (final r in rows)
              TableRow(
                decoration: r.children.any((c) => c.localName == 'th') ? const BoxDecoration(color: _page) : null,
                children: [
                  for (var i = 0; i < width; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: i < r.children.length
                          ? ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 240),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: _sub(
                                  r.children[i].nodes,
                                  r.children[i].localName == 'th' ? s.copyWith(fontWeight: FontWeight.w800) : s,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A picture inside question text, no wider than the screen allows.
class ExamImage extends StatelessWidget {
  const ExamImage(this.url, {super.key, this.maxHeight = 280});

  final String url;
  final double maxHeight;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: MediaQuery.sizeOf(context).width - 48),
          child: Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        ),
      );
}

/// A code-drawn question figure (geometry, graphs, circuits) — the web's QuestionFigure.
/// The server allow-lists the markup; flutter_svg draws shapes only, never runs scripts.
class QuestionFigure extends StatelessWidget {
  const QuestionFigure(this.svg, {super.key});

  final String svg;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 288),
          child: SvgPicture.string(
            svg,
            fit: BoxFit.contain,
            semanticsLabel: 'Question figure',
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      );
}
