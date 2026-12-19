import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/data/exam_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

// Ported from edufill-app/lib/features/tests/exam_history_screen.dart.

const _accent = Color(0xFF6154D9);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);

enum _Filter { all, tests, practice }

String _n(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);

/// Every exam the student handed in, newest first, 50 at a time.
class ExamHistoryScreen extends ConsumerStatefulWidget {
  const ExamHistoryScreen({super.key});

  @override
  ConsumerState<ExamHistoryScreen> createState() => _ExamHistoryScreenState();
}

class _ExamHistoryScreenState extends ConsumerState<ExamHistoryScreen> {
  _Filter _filter = _Filter.all;
  String _search = '';
  final List<ExamAttemptSummary> _older = [];
  ExamHistoryPage? _last;
  bool _loading = false;
  String? _error;

  /// Bumped on refresh, so a page still loading from before is dropped.
  int _generation = 0;

  Future<void> _loadMore(ExamHistoryPage first) async {
    final last = _last ?? first;
    if (_loading || !last.hasMore) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await ref.read(examHistoryPageProvider(last.page + 1).future);
      if (!mounted || generation != _generation) return;
      setState(() {
        final ids = {...first.items.map((a) => a.resultId), ..._older.map((a) => a.resultId)};
        _older.addAll(next.items.where((a) => ids.add(a.resultId)));
        _last = next;
      });
    } on DioException catch (e) {
      if (mounted && generation == _generation) setState(() => _error = apiMessage(e));
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firstPage = ref.watch(examHistoryPageProvider(1));
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(title: const Text('Result history')),
      body: firstPage.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _accent)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(
                  onPressed: () => ref.invalidate(examHistoryPageProvider(1)), child: const Text('Try again')),
            ]),
          ),
        ),
        data: (first) {
          final all = [...first.items, ..._older];
          final results = all.where((a) =>
              (_filter == _Filter.all || (_filter == _Filter.practice) == (a.type == 'practice_quiz')) &&
              a.title.toLowerCase().contains(_search.toLowerCase()));
          return RefreshIndicator(
            color: _accent,
            onRefresh: () async {
              setState(() {
                _generation++;
                _older.clear();
                _last = null;
                _loading = false;
                _error = null;
              });
              ref.invalidate(examHistoryPageProvider);
              await ref.read(examHistoryPageProvider(1).future).catchError((_) => first);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search loaded results',
                    prefixIcon: Icon(Icons.search_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  for (final f in _Filter.values)
                    ChoiceChip(
                      label: Text(switch (f) {
                        _Filter.all => 'All',
                        _Filter.tests => 'Tests',
                        _Filter.practice => 'Practice',
                      }),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                ]),
                const SizedBox(height: 12),
                if (results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      all.isEmpty ? 'No submitted results yet.' : 'No matching results in the loaded pages.',
                      style: const TextStyle(color: _muted),
                    ),
                  ),
                for (final a in results) ExamResultTile(attempt: a),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626))),
                  ),
                if ((_last ?? first).hasMore)
                  OutlinedButton(
                    onPressed: _loading ? null : () => _loadMore(first),
                    child: Text(_loading ? 'Loading…' : 'Load older results'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One handed-in attempt; opens its result.
class ExamResultTile extends StatelessWidget {
  const ExamResultTile({super.key, required this.attempt});

  final ExamAttemptSummary attempt;

  @override
  Widget build(BuildContext context) {
    final a = attempt;
    final (label, color, background) = a.awaitingGrading
        ? ('Awaiting grading', const Color(0xFFB45309), const Color(0xFFFEF3C7))
        // No score yet (result not released): not a fail.
        : a.percent == null
            ? ('Submitted', _muted, _line)
            : a.passed
                ? ('${a.percent}% · Passed', const Color(0xFF15803D), const Color(0xFFDCFCE7))
                : ('${a.percent}% · Failed', const Color(0xFFDC2626), const Color(0xFFFEE2E2));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.push('/student/exams/${a.quizId}/result/${a.resultId}'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
              const SizedBox(height: 4),
              Text(
                [
                  if (a.score != null && a.totalMark != null && !a.awaitingGrading)
                    '${_n(a.score!)} / ${_n(a.totalMark!)} marks',
                  if (a.submittedAt != null) DateFormat('d MMM yyyy, h:mm a').format(a.submittedAt!),
                ].join(' · '),
                style: const TextStyle(fontSize: 12.5, color: _muted),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
                child: Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
