import 'package:dio/dio.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/teacher_standalone/more/intelligence/intelligence_data.dart';
import 'package:edveo/features/teacher_standalone/more/study_plan/teacher_study_plan_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

const _brand = Color(0xFF4F46E5);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _bg = Color(0xFFF9FAFB);

/// Risk and score colours, as the website's bands: under 30, 30–49, 50–69, 70+.
Color riskColour(String risk) => switch (risk) {
      'critical' => const Color(0xFFDC2626),
      'high' => const Color(0xFFEA580C),
      'medium' => const Color(0xFFD97706),
      'low' => const Color(0xFF16A34A),
      _ => const Color(0xFF9CA3AF),
    };

Color scoreColour(double s) => riskColour(s < 30 ? 'critical' : s < 50 ? 'high' : s < 70 ? 'medium' : 'low');

/// Scores are out of 100; written so, as these screens also show real percentages beside them.
String _pct(double v) => '${v.round()}/100';

AppBar _bar(String title, [String? sub]) => AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        if (sub != null) Text(sub, style: const TextStyle(fontSize: 12, color: _muted), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );

Widget _box({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
      child: child,
    );

Widget _heading(String t) =>
    Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)));

Widget _scoreBar(String label, double? score, {String? note}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: _ink, fontWeight: FontWeight.w600))),
          Text(score == null ? '—' : _pct(score), style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ((score ?? 0) / 100).clamp(0, 1),
            minHeight: 6,
            backgroundColor: _line,
            color: score == null ? _line : scoreColour(score),
          ),
        ),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note, style: const TextStyle(fontSize: 12, color: _muted))),
      ]),
    );

Widget _riskPill(String risk) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: riskColour(risk).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(riskLabels[risk] ?? risk, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: riskColour(risk))),
    );

Widget? _trendIcon(String? trend) => switch (trend) {
      'rising' => const Icon(Icons.trending_up_rounded, size: 18, color: Color(0xFF16A34A)),
      'declining' => const Icon(Icons.trending_down_rounded, size: 18, color: Color(0xFFD97706)),
      'critical_decline' => const Icon(Icons.trending_down_rounded, size: 18, color: Color(0xFFDC2626)),
      _ => null,
    };

Widget _problem(Object e, VoidCallback retry) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
          TextButton(onPressed: retry, child: const Text('Try again')),
        ]),
      ),
    );

// ── Overview ────────────────────────────────────────────────────────────────

final _summaryProvider = FutureProvider.autoDispose.family<CohortSummary, String>(
    (ref, mode) => ref.read(intelligenceApiProvider).summary(mode));

/// The cohort at a glance for one lane (offline or online, never mixed, as on the website).
class IntelligenceScreen extends ConsumerStatefulWidget {
  const IntelligenceScreen({super.key});

  @override
  ConsumerState<IntelligenceScreen> createState() => _IntelligenceScreenState();
}

class _IntelligenceScreenState extends ConsumerState<IntelligenceScreen> {
  late String _mode = defaultMode(ref.read(currentMeProvider));

  void _roster({String? risk, int? batchId, String? batchName}) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => RosterScreen(mode: _mode, risk: risk, batchId: batchId, batchName: batchName),
      ));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_summaryProvider(_mode));
    return Scaffold(
      backgroundColor: _bg,
      appBar: _bar('Student intelligence'),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(_summaryProvider(_mode).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'offline', label: Text('Offline'), icon: Icon(Icons.school_outlined)),
                ButtonSegment(value: 'online', label: Text('Online'), icon: Icon(Icons.smart_display_outlined)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 12),
            ...async.when(
              loading: () => [const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
              error: (e, _) => [_problem(e, () => ref.invalidate(_summaryProvider(_mode)))],
              data: _overview,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _overview(CohortSummary s) {
    if (s.total == 0) {
      return [
        const Padding(
          padding: EdgeInsets.only(top: 48),
          child: Text('No students in this group yet.', textAlign: TextAlign.center, style: TextStyle(color: _muted)),
        ),
      ];
    }
    final online = _mode == 'online';
    return [
      _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${s.total} students', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
            ),
            if (s.updatedAt != null)
              Text('Updated ${DateFormat('d MMM').format(s.updatedAt!)}', style: const TextStyle(fontSize: 12, color: _muted)),
          ]),
          const SizedBox(height: 10),
          InkWell(
            onTap: () => _roster(risk: 'at_risk'),
            child: Row(children: [
              Text('${s.atRisk}', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: riskColour('critical'))),
              const SizedBox(width: 8),
              const Expanded(child: Text('at risk (score under 50)', style: TextStyle(color: _ink))),
              const Icon(Icons.chevron_right_rounded, color: _muted),
            ]),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in riskLabels.entries)
              ActionChip(
                avatar: CircleAvatar(backgroundColor: riskColour(e.key), radius: 5),
                label: Text('${e.value} ${s.risk[e.key] ?? 0}'),
                onPressed: () => _roster(risk: e.key),
              ),
          ]),
          const SizedBox(height: 10),
          Text(
            [
              '${s.declining} falling',
              '${s.rising} improving',
              online
                  ? '${s.lowActivity} rarely active (${s.lowActivityPct}%)'
                  : '${s.lowAttendance} with low attendance (${s.lowAttendancePct}%)',
            ].join(' · '),
            style: const TextStyle(fontSize: 13, color: _muted),
          ),
        ]),
      ),
      if (s.areas.isNotEmpty)
        _box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('Average by area'),
            for (final a in s.areas)
              _scoreBar(areaLabels[a.key] ?? a.key, a.average,
                  note: a.average == null ? 'No data yet' : '${a.students} students measured'),
          ]),
        ),
      if (s.batches.isNotEmpty)
        _box(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('Batches, most at risk first'),
            for (final b in s.batches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
                subtitle: Text('${b.students} students · ${b.atRisk} at risk'
                    '${b.average == null ? '' : ' · average ${_pct(b.average!)}'}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _roster(batchId: b.id, batchName: b.name),
              ),
          ]),
        ),
      FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: _brand, minimumSize: const Size.fromHeight(48)),
        onPressed: _roster,
        icon: const Icon(Icons.people_alt_outlined),
        label: const Text('All students'),
      ),
    ];
  }
}

// ── Roster ──────────────────────────────────────────────────────────────────

/// Students in one lane, lowest score first, filtered by risk, batch and name.
class RosterScreen extends ConsumerStatefulWidget {
  const RosterScreen({super.key, required this.mode, this.risk, this.batchId, this.batchName});

  final String mode;
  final String? risk;
  final int? batchId;
  final String? batchName;

  @override
  ConsumerState<RosterScreen> createState() => _RosterScreenState();
}

class _RosterScreenState extends ConsumerState<RosterScreen> {
  final _search = TextEditingController();
  late String? _risk = widget.risk;
  final List<StudentRow> _rows = [];
  int _page = 0;
  bool _more = true, _loading = false;
  Object? _error;

  /// Drops pages still on the way when a filter changes.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(fresh: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool fresh = false}) async {
    if (fresh) {
      _generation++;
      _rows.clear();
      _page = 0;
      _more = true;
    }
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(intelligenceApiProvider).students(widget.mode, _page + 1,
          risk: _risk, search: _search.text, batchId: widget.batchId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _page++;
        _more = r.more;
        _rows.addAll(r.rows);
        _loading = false;
      });
    } on DioException catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: _bar('Students', [widget.mode == 'online' ? 'Online' : 'Offline', ?widget.batchName].join(' · ')),
      body: RefreshIndicator(
        onRefresh: () => _load(fresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(fresh: true),
              decoration: InputDecoration(
                hintText: 'Search by name or email',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final f in riskFilters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f.value),
                      selected: _risk == f.key,
                      onSelected: (_) {
                        setState(() => _risk = f.key);
                        _load(fresh: true);
                      },
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            for (final s in _rows)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
                child: ListTile(
                  title: Text(s.name.isEmpty ? 'Student' : s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      _riskPill(s.risk),
                      if (!s.noData && s.weakest != null)
                        Text('Weakest: ${areaLabels[s.weakest] ?? s.weakest}', style: const TextStyle(fontSize: 12, color: _muted)),
                    ]),
                  ),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    ?_trendIcon(s.trend),
                    const SizedBox(width: 4),
                    Text(s.noData ? '—' : _pct(s.score),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: s.noData ? _muted : scoreColour(s.score))),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => StudentIntelligenceScreen(studentId: s.id, name: s.name),
                  )),
                ),
              ),
            if (_error != null)
              _problem(_error!, _load)
            else if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_more)
              Center(child: OutlinedButton(onPressed: _load, child: const Text('Load more')))
            else if (_rows.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Text('No students match.', textAlign: TextAlign.center, style: TextStyle(color: _muted)),
              ),
          ],
        ),
      ),
    );
  }
}

// ── One student ─────────────────────────────────────────────────────────────

final _studentProvider = FutureProvider.autoDispose.family<
    ({StudentDetail detail, List<({DateTime date, double score})> history, List<TopicRow> topics}), int>((ref, id) async {
  final api = ref.read(intelligenceApiProvider);
  final r = await Future.wait<Object>([api.student(id), api.history(id), api.topics(id)]);
  return (
    detail: r[0] as StudentDetail,
    history: r[1] as List<({DateTime date, double score})>,
    topics: weakestFirst(r[2] as List<TopicRow>),
  );
});

/// One student: overall score and risk, each part of the score, the score over time, and topic mastery.
class StudentIntelligenceScreen extends ConsumerStatefulWidget {
  const StudentIntelligenceScreen({super.key, required this.studentId, required this.name});

  final int studentId;
  final String name;

  @override
  ConsumerState<StudentIntelligenceScreen> createState() => _StudentIntelligenceScreenState();
}

class _StudentIntelligenceScreenState extends ConsumerState<StudentIntelligenceScreen> {
  bool _allTopics = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_studentProvider(widget.studentId));
    return Scaffold(
      backgroundColor: _bg,
      appBar: _bar(widget.name.isEmpty ? 'Student' : widget.name),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _problem(e, () => ref.invalidate(_studentProvider(widget.studentId))),
        data: (d) => RefreshIndicator(
          onRefresh: () => ref.refresh(_studentProvider(widget.studentId).future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _header(d.detail),
              if (canManageStudyPlans(ref))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => TeacherStudyPlanScreen(studentId: widget.studentId, name: widget.name),
                    )),
                    icon: const Icon(Icons.route_outlined),
                    label: const Text('Study plan'),
                  ),
                ),
              ..._parts(d.detail),
              if (hasSyllabusLane(ref.watch(currentMeProvider))) _ExamReadiness(studentId: widget.studentId),
              _history(d.history),
              ..._topics(d.topics),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(StudentDetail s) {
    final noData = s.risk == 'not_enough_data';
    return _box(
      child: Row(children: [
        Text(noData ? '—' : _pct(s.score),
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: noData ? _muted : scoreColour(s.score))),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _riskPill(s.risk),
            const SizedBox(height: 6),
            if (s.trend != null)
              Row(children: [
                ?_trendIcon(s.trend),
                const SizedBox(width: 4),
                Text(
                  switch (s.trend) {
                    'rising' => 'Improving',
                    'declining' => 'Falling',
                    'critical_decline' => 'Falling fast',
                    _ => 'Steady',
                  },
                  style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
                ),
              ]),
            if (s.batches.isNotEmpty)
              Text(s.batches.join(', '), style: const TextStyle(fontSize: 12, color: _muted), maxLines: 2, overflow: TextOverflow.ellipsis),
            if (s.updatedAt != null)
              Text('Updated ${DateFormat('d MMM, h:mm a').format(s.updatedAt!)}', style: const TextStyle(fontSize: 12, color: _muted)),
          ]),
        ),
      ]),
    );
  }

  List<Widget> _parts(StudentDetail s) => [
        _box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('What the score is made of'),
            if (s.parts.isEmpty)
              const Text('Nothing measured yet: no tests, courses, attendance or assignments.', style: TextStyle(color: _muted))
            else
              for (final p in s.parts) _scoreBar(p.label, p.score, note: p.facts.join('\n')),
          ]),
        ),
      ];

  Widget _history(List<({DateTime date, double score})> h) {
    if (h.length < 2) return const SizedBox.shrink();
    final start = h.first.date;
    return _box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _heading('Score over time'),
        SizedBox(
          height: 160,
          child: LineChart(LineChartData(
            minY: 0,
            maxY: 100,
            gridData: const FlGridData(show: true, drawVerticalLine: false, horizontalInterval: 25),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 25, reservedSize: 28)),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  interval: (h.last.date.difference(start).inDays / 3).clamp(1, 365).toDouble(),
                  getTitlesWidget: (v, _) => Text(DateFormat('d MMM').format(start.add(Duration(days: v.round()))),
                      style: const TextStyle(fontSize: 10, color: _muted)),
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [for (final p in h) FlSpot(p.date.difference(start).inDays.toDouble(), p.score)],
                color: _brand,
                barWidth: 2.5,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(show: true, color: _brand.withValues(alpha: 0.08)),
              ),
            ],
          )),
        ),
      ]),
    );
  }

  List<Widget> _topics(List<TopicRow> topics) {
    final shown = _allTopics ? topics : topics.take(10).toList();
    return [
      _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _heading('Topics, weakest first'),
          if (topics.isEmpty)
            const Text('No topic data yet. It comes from test questions tagged to a topic.', style: TextStyle(color: _muted))
          else ...[
            for (final t in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.topic, style: const TextStyle(fontWeight: FontWeight.w600, color: _ink)),
                      Text(
                        [t.subject, t.chapter].where((x) => x.isNotEmpty).join(' › '),
                        style: const TextStyle(fontSize: 12, color: _muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(masteryLabels[t.level] ?? t.level,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _masteryColour(t.level))),
                    if (t.attempted > 0)
                      Text('${t.correct}/${t.attempted} right', style: const TextStyle(fontSize: 12, color: _muted)),
                  ]),
                ]),
              ),
            if (topics.length > 10)
              TextButton(
                onPressed: () => setState(() => _allTopics = !_allTopics),
                child: Text(_allTopics ? 'Show fewer' : 'Show all ${topics.length} topics'),
              ),
          ],
        ]),
      ),
    ];
  }

  Color _masteryColour(String level) => switch (level) {
        'weak' => riskColour('critical'),
        'developing' => riskColour('medium'),
        'proficient' => const Color(0xFF2563EB),
        'mastered' => riskColour('low'),
        _ => _muted,
      };
}

// ── Exam readiness and learning gaps ────────────────────────────────────────

final _examsProvider = FutureProvider.autoDispose.family<List<GapExam>, int>(
    (ref, id) => ref.read(intelligenceApiProvider).exams(id));

final _examScoresProvider = FutureProvider.autoDispose.family<({Readiness readiness, Gaps gaps}), ({int student, int exam})>(
    (ref, k) async {
  final api = ref.read(intelligenceApiProvider);
  final r = await Future.wait<Object>([api.readiness(k.student, k.exam), api.gaps(k.student, k.exam)]);
  return (readiness: r[0] as Readiness, gaps: r[1] as Gaps);
});

Color readinessColour(double s) => s >= 75
    ? const Color(0xFF16A34A)
    : s >= 55
        ? const Color(0xFF2563EB)
        : s >= 35
            ? const Color(0xFFD97706)
            : const Color(0xFFDC2626);

/// Readiness for one exam (coverage × 35% + mastery × 45% + consistency × 20%, worked out on the
/// server) and the syllabus topics to work on, for the exam picked here.
class _ExamReadiness extends ConsumerStatefulWidget {
  const _ExamReadiness({required this.studentId});
  final int studentId;

  @override
  ConsumerState<_ExamReadiness> createState() => _ExamReadinessState();
}

class _ExamReadinessState extends ConsumerState<_ExamReadiness> {
  int? _examId;

  @override
  Widget build(BuildContext context) {
    final exams = ref.watch(_examsProvider(widget.studentId));
    return exams.when(
      // A placeholder of about the card's height, so the page doesn't jump when it arrives.
      loading: () => _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _heading('Exam readiness'),
          const SizedBox(height: 60, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        ]),
      ),
      error: (e, _) => _box(child: _problem(e, () => ref.invalidate(_examsProvider(widget.studentId)))),
      data: (list) {
        if (list.isEmpty) {
          return _box(
            child: const Text('Exam readiness: no exams set up yet. Add an exam and its syllabus topics on the website.',
                style: TextStyle(color: _muted)),
          );
        }
        final examId = _examId ?? firstScorable(list)?.id;
        return Column(children: [
          _box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _heading('Exam readiness'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in list)
                  ChoiceChip(
                    label: Text('${e.name} · ${e.topics} topics'),
                    selected: e.id == examId,
                    // No syllabus topics: nothing to score against.
                    onSelected: e.topics == 0 ? null : (_) => setState(() => _examId = e.id),
                  ),
              ]),
              const SizedBox(height: 12),
              if (examId == null)
                const Text('None of these exams has syllabus topics yet. Add them on the website.',
                    style: TextStyle(color: _muted))
              else
                ...ref.watch(_examScoresProvider((student: widget.studentId, exam: examId))).when(
                      loading: () => [const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))],
                      error: (e, _) => [
                        _problem(e, () => ref.invalidate(_examScoresProvider((student: widget.studentId, exam: examId)))),
                      ],
                      data: (s) => _readiness(s.readiness),
                    ),
            ]),
          ),
          if (examId != null)
            if (ref.watch(_examScoresProvider((student: widget.studentId, exam: examId))).valueOrNull case final s?)
              ..._gaps(s.gaps),
        ]);
      },
    );
  }

  List<Widget> _readiness(Readiness r) {
    if (!r.ready) {
      return [const Text('This exam has no syllabus topics yet, so it can\'t be scored.', style: TextStyle(color: _muted))];
    }
    final colour = readinessColour(r.score);
    final levels = [for (final e in r.levels.entries) if (e.value > 0) '${masteryLabels[e.key]} ${e.value}'];
    return [
      Row(children: [
        Text('${r.score.round()}', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: colour)),
        const Text(' /100', style: TextStyle(fontSize: 15, color: _muted)),
        const SizedBox(width: 12),
        Text(readinessLabel(r.score), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: colour)),
      ]),
      const SizedBox(height: 10),
      _scoreBar('Syllabus covered', r.coverage, note: '${r.attemptedTopics} of ${r.totalTopics} topics attempted'),
      _scoreBar('Topic mastery', r.mastery, note: levels.isEmpty ? null : levels.join(' · ')),
      _scoreBar(
        'Consistency',
        r.consistency,
        note: r.consistencyMeasured ? 'From ${r.quizzesUsed} tests for this exam' : 'Too few tests yet, so counted as 50',
      ),
      const Text('Readiness = coverage 35% + mastery 45% + consistency 20%', style: TextStyle(fontSize: 11.5, color: _muted)),
    ];
  }

  List<Widget> _gaps(Gaps g) {
    if (!g.ready) return const [];
    return [
      _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _heading('Learning gaps'),
          _scoreBar('Syllabus attempted', g.coveragePct, note: '${g.attemptedTopics} of ${g.totalTopics} topics'),
          _GapGroup(
            title: 'Never attempted',
            colour: riskColour('critical'),
            topics: g.critical,
            empty: 'Every syllabus topic has been attempted.',
          ),
          _GapGroup(
            title: 'Weak (0–40% right)',
            colour: riskColour('high'),
            topics: g.high,
            empty: 'No weak topics.',
          ),
          _GapGroup(
            title: 'Developing (40–60% right)',
            colour: riskColour('medium'),
            topics: g.moderate,
            empty: 'No developing topics.',
          ),
        ]),
      ),
    ];
  }
}

/// One severity of gaps: count, then the topics (first five, the rest on tap).
class _GapGroup extends StatefulWidget {
  const _GapGroup({required this.title, required this.colour, required this.topics, required this.empty});
  final String title, empty;
  final Color colour;
  final List<GapTopic> topics;

  @override
  State<_GapGroup> createState() => _GapGroupState();
}

class _GapGroupState extends State<_GapGroup> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.topics;
    final shown = _all ? t : t.take(5).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(radius: 5, backgroundColor: widget.colour),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, color: _ink))),
          Text('${t.length}', style: TextStyle(fontWeight: FontWeight.w800, color: widget.colour)),
        ]),
        const SizedBox(height: 4),
        if (t.isEmpty)
          Text(widget.empty, style: const TextStyle(fontSize: 12.5, color: _muted))
        else ...[
          for (final x in shown)
            Padding(
              padding: const EdgeInsets.only(left: 18, bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.topic, style: const TextStyle(color: _ink)),
                    if (x.where.isNotEmpty)
                      Text(x.where, style: const TextStyle(fontSize: 12, color: _muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
                if (x.rate != null) Text('${x.rate!.round()}%', style: const TextStyle(fontSize: 12.5, color: _muted)),
              ]),
            ),
          if (t.length > 5)
            TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Show fewer' : 'Show all ${t.length}'),
            ),
        ],
      ]),
    );
  }
}
