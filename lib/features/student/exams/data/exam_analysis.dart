import 'exam_data.dart';

/// Time spent on each question while an exam is open, sent with the paper as `question_times`.
class QuestionClock {
  QuestionClock([DateTime Function()? now]) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// question id → milliseconds.
  // shortcut: counts this sitting only; keep it in ExamBackup if students often reopen exams.
  final Map<int, int> ms = {};
  int? _on;
  DateTime? _since;

  void show(int questionId) {
    pause();
    _on = questionId;
    resume();
  }

  /// The app left the screen, or the paper is being handed in.
  void pause() {
    final on = _on, since = _since;
    if (on != null && since != null) ms[on] = (ms[on] ?? 0) + _now().difference(since).inMilliseconds;
    _since = null;
  }

  void resume() => _since ??= _now();
}

/// How one subject or chapter went in a marked attempt.
class Tally {
  Tally._(this.name, Iterable<ExamResponse> responses) {
    for (final r in responses) {
      if (!r.answered) {
        skipped++;
      } else if (r.correct == true) {
        right++;
      } else if (r.correct == false) {
        wrong++;
      }
      // Marks not scored, negative marking included. An answer without marks isn't counted.
      // shortcut: the unused half of an "OR" pair counts as lost, fix if written papers need it.
      final lost = r.question!.grade - (r.marks ?? 0);
      if ((r.marks != null || !r.answered) && lost > 0) this.lost += lost;
      final t = r.time;
      if (t != null) {
        time += t;
        timed++;
      }
    }
  }

  final String name;
  int right = 0;
  int wrong = 0;
  int skipped = 0;
  double lost = 0;
  Duration time = Duration.zero;

  /// How many questions have a recorded time.
  int timed = 0;
  List<Tally> chapters = const [];
}

/// Subjects with their chapters, the most marks lost first. Empty when no question says where it
/// belongs, so there is nothing to split by.
List<Tally> analyse(List<ExamResponse> responses) {
  final known = responses.where((r) => r.question != null).toList();
  if (!known.any((r) => r.question!.subject != null || r.question!.chapter != null)) return const [];

  List<Tally> group(List<ExamResponse> list, String? Function(ResultQuestion) key) {
    final groups = <String, List<ExamResponse>>{};
    for (final r in list) {
      (groups[key(r.question!) ?? 'Other'] ??= []).add(r);
    }
    return [for (final e in groups.entries) Tally._(e.key, e.value)]..sort((a, b) => b.lost.compareTo(a.lost));
  }

  return [
    for (final s in group(known, (q) => q.subject))
      s
        ..chapters = group(
          known.where((r) => (r.question!.subject ?? 'Other') == s.name).toList(),
          (q) => q.chapter,
        ),
  ];
}
