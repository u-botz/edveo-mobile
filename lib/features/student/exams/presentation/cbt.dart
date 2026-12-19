import 'package:flutter/material.dart';

import '../data/exam_data.dart';

/// The NTA computer-based-test screen's pieces (JEE / NEET style), as the web's CBT layout
/// (frontend/features/student/quizzes/ui/attempt/cbt-*.tsx). Copied from edufill-app's cbt.dart.

const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);

/// A question's palette state. "Marked" is the exam's flag for review.
enum CbtStatus { notVisited, notAnswered, answered, marked, answeredMarked }

CbtStatus cbtStatus({required bool visited, required bool answered, required bool marked}) {
  if (!visited) return CbtStatus.notVisited;
  if (answered && marked) return CbtStatus.answeredMarked;
  if (answered) return CbtStatus.answered;
  if (marked) return CbtStatus.marked;
  return CbtStatus.notAnswered;
}

/// One section of the paper (Physics, Chemistry…), in paper order. Questions with no section
/// form "General", as on the web.
class CbtSection {
  CbtSection({required this.id, required this.title, required this.minutes, required this.negative});

  final int? id;
  final String title;

  /// Shown, not enforced — the web shows a section's time the same way.
  final int minutes;
  final double? negative;
  final List<int> indexes = [];

  int get first => indexes.first;
}

List<CbtSection> cbtSections(List<ExamQuestion> qs) {
  final byId = <int?, CbtSection>{};
  for (final (i, q) in qs.indexed) {
    byId
        .putIfAbsent(
          q.sectionId,
          () => CbtSection(
              id: q.sectionId, title: q.section ?? 'General', minutes: q.sectionMinutes, negative: q.sectionNegative),
        )
        .indexes
        .add(i);
  }
  return byId.values.toList();
}

/// A section's counts, for the summary in the palette and the submit check.
class CbtStats {
  CbtStats(this.title, Iterable<CbtStatus> statuses) {
    for (final s in statuses) {
      total++;
      switch (s) {
        case CbtStatus.answered:
          answered++;
        case CbtStatus.answeredMarked:
          answeredMarked++;
        case CbtStatus.marked:
          marked++;
        case CbtStatus.notVisited:
          notVisited++;
        case CbtStatus.notAnswered:
          notAnswered++;
      }
    }
  }

  final String title;
  int total = 0, answered = 0, answeredMarked = 0, marked = 0, notVisited = 0, notAnswered = 0;

  /// What the submit check shows: answered (marked or not), not answered (incl. never opened), marked.
  int get answeredAll => answered + answeredMarked;
  int get unansweredAll => notAnswered + notVisited;
  int get markedAll => marked + answeredMarked;
}

/// "+4 / −1" for a question: its own marks, the section's negative marking (else the exam's).
String markingScheme(double marks, double? negative) {
  String n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2).replaceAll(RegExp(r'0$'), '');
  return negative != null && negative > 0 ? '+${n(marks)} / −${n(negative)}' : '+${n(marks)}';
}

/// NTA colours: grey not visited, red not answered, green answered, purple marked; answered and
/// marked is purple with a flag.
abstract final class CbtColors {
  static const notVisited = Color(0xFFE3E7EC);
  static const notAnswered = Color(0xFFBD2935);
  static const answered = Color(0xFF237A45);
  static const marked = Color(0xFF7C4DDB);

  static Color of(CbtStatus s) => switch (s) {
        CbtStatus.notVisited => notVisited,
        CbtStatus.notAnswered => notAnswered,
        CbtStatus.answered => answered,
        CbtStatus.marked || CbtStatus.answeredMarked => marked,
      };

  static String label(CbtStatus s) => switch (s) {
        CbtStatus.notVisited => 'Not visited',
        CbtStatus.notAnswered => 'Not answered',
        CbtStatus.answered => 'Answered',
        CbtStatus.marked => 'Marked for review',
        CbtStatus.answeredMarked => 'Answered & marked',
      };
}

class CbtCell extends StatelessWidget {
  const CbtCell({super.key, required this.number, required this.status, this.current = false, this.onTap, this.size = 48});

  final int number;
  final CbtStatus status;
  final bool current;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bg = CbtColors.of(status);
    final light = status == CbtStatus.notVisited;
    final extent = size * MediaQuery.textScalerOf(context).scale(1);
    final label = onTap == null
        ? '${CbtColors.label(status)}: $number'
        : 'Question $number, ${CbtColors.label(status)}${current ? ', current question' : ''}';
    final marker = switch (status) {
      CbtStatus.answered => Icons.check_rounded,
      CbtStatus.notAnswered => Icons.remove_rounded,
      CbtStatus.notVisited => Icons.circle_outlined,
      CbtStatus.marked => Icons.flag_rounded,
      CbtStatus.answeredMarked => Icons.flag_circle_rounded,
    };
    return Semantics(
      label: label,
      button: onTap != null,
      selected: current,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: extent,
          height: extent,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: current ? _ink : bg, width: current ? 3 : 1),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Text('$number',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: light ? Colors.black87 : Colors.white, fontSize: size * 0.30)),
            if (onTap != null)
              Positioned(
                right: 2,
                bottom: 2,
                child: Icon(marker, size: 12, color: light ? Colors.black87 : Colors.white),
              ),
          ]),
        ),
      ),
    );
  }
}

class CbtLegend extends StatelessWidget {
  const CbtLegend({super.key, this.counts});

  /// How many questions are in each state, shown in its swatch.
  final Map<CbtStatus, int>? counts;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 16, runSpacing: 8, children: [
        for (final s in CbtStatus.values)
          Row(mainAxisSize: MainAxisSize.min, children: [
            CbtCell(number: counts?[s] ?? 0, status: s, size: 26),
            const SizedBox(width: 6),
            Text(CbtColors.label(s), style: const TextStyle(fontSize: 12.5, color: _muted)),
          ]),
      ]);
}

/// Per-section counts: the web's section summary and its submit check.
class CbtSummaryTable extends StatelessWidget {
  const CbtSummaryTable({super.key, required this.stats});

  final List<CbtStats> stats;

  @override
  Widget build(BuildContext context) {
    TableRow row(List<String> cells, {bool head = false}) => TableRow(children: [
          for (final (i, c) in cells.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              child: Text(
                c,
                textAlign: i == 0 ? TextAlign.left : TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: head ? _muted : _ink,
                  fontWeight: head || i == 0 ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
        ]);
    return Table(
      columnWidths: const {0: FlexColumnWidth(2)},
      border: const TableBorder(horizontalInside: BorderSide(color: _line)),
      children: [
        row(['Section', 'Answered', 'Not ans.', 'Marked'], head: true),
        for (final s in stats) row([s.title, '${s.answeredAll}', '${s.unansweredAll}', '${s.markedAll}']),
        if (stats.length > 1)
          row([
            'Total',
            '${stats.fold(0, (n, s) => n + s.answeredAll)}',
            '${stats.fold(0, (n, s) => n + s.unansweredAll)}',
            '${stats.fold(0, (n, s) => n + s.markedAll)}',
          ]),
      ],
    );
  }
}
