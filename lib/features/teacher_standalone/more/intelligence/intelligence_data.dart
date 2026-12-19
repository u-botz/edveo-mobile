import 'package:dio/dio.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Student Intelligence, as the website's /admin/student-intelligence, on its routes
// (/api/tenant/analytics/…, module.student_analytics + student_analytics.view): the cohort
// summary, the student list, and one student's scores, history and topic mastery.

// A profile without the module list (saved by an older app) shows nothing rather than a 403.
bool canUseIntelligence(MeModel? me) =>
    me?.entitledModules != null &&
    me!.hasModule('module.student_analytics') &&
    me.hasCapability('student_analytics.view');

/// The website's default lane: offline where the institute keeps student registers, else online.
String defaultMode(MeModel? me) => (me?.hasModule('module.erp.student_attendance') ?? false) ? 'offline' : 'online';

double? _numOrNull(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
double _num(Object? v) => _numOrNull(v) ?? 0;

/// Risk bands as the website shows them. not_enough_data is no activity yet, not a severity.
const riskLabels = {
  'critical': 'Critical',
  'high': 'High risk',
  'medium': 'Medium',
  'low': 'Low risk',
  'not_enough_data': 'Not enough data',
};

const areaLabels = {
  'tests': 'Tests',
  'course': 'Course progress',
  'attendance': 'Attendance',
  'assignments': 'Assignments',
  'activity': 'Daily activity',
};

const masteryLabels = {
  'mastered': 'Mastered',
  'proficient': 'Proficient',
  'developing': 'Developing',
  'weak': 'Weak',
  'not_attempted': 'Not attempted',
};

/// The roster's risk filters, as on the website; null = all, at_risk = critical + high.
const riskFilters = <String?, String>{
  null: 'All',
  'at_risk': 'At risk',
  'critical': 'Critical',
  'high': 'High risk',
  'medium': 'Medium',
  'low': 'Low risk',
  'not_enough_data': 'Not enough data',
};

class CohortSummary {
  CohortSummary.fromJson(Map<String, dynamic> j)
      : total = J.integer(j['total']),
        risk = {for (final k in riskLabels.keys) k: J.integer(J.map(j['risk'])[k])},
        declining = J.integer(j['declining']),
        rising = J.integer(j['rising']),
        lowAttendance = J.integer(j['low_attendance']),
        lowAttendancePct = J.integer(j['low_attendance_pct']),
        lowActivity = J.integer(j['low_activity']),
        lowActivityPct = J.integer(j['low_activity_pct']),
        areas = [
          for (final a in J.list(j['areas']))
            (key: J.str(a['key']), students: J.integer(a['students']), average: _numOrNull(a['average'])),
        ],
        batches = [
          for (final b in J.list(j['batches']))
            (
              id: J.integer(b['id']),
              name: J.str(b['name']),
              students: J.integer(b['students']),
              atRisk: J.integer(b['at_risk']),
              average: _numOrNull(b['average']),
            ),
        ],
        updatedAt = DateTime.tryParse(J.str(j['updated_at']))?.toLocal();

  final int total;
  final Map<String, int> risk;
  final int declining, rising, lowAttendance, lowAttendancePct, lowActivity, lowActivityPct;
  final List<({String key, int students, double? average})> areas;

  /// Active batches, worst share at risk first (server order).
  final List<({int id, String name, int students, int atRisk, double? average})> batches;
  final DateTime? updatedAt;

  int get atRisk => (risk['critical'] ?? 0) + (risk['high'] ?? 0);
}

class StudentRow {
  StudentRow.fromJson(Map<String, dynamic> j)
      : id = J.integer(j['student_id']),
        name = J.str(j['student_name']),
        score = _num(j['overall_score']),
        risk = J.str(j['risk_level']),
        trend = J.strOrNull(j['trend']),
        weakest = J.strOrNull(j['weakest_area']),
        batches = [for (final b in J.list(j['batches'])) J.str(b['name'])];

  final int id;
  final String name;
  final double score;
  final String risk;

  /// rising · stable · declining · critical_decline
  final String? trend;
  final String? weakest;
  final List<String> batches;

  bool get noData => risk == 'not_enough_data';
}

/// One part of a student's score: tests, course, attendance, assignments, online activity.
class ScorePart {
  const ScorePart(this.label, this.score, this.facts);
  final String label;

  /// Null when nothing in this part is scored yet (e.g. tests still being marked).
  final double? score;

  /// Plain lines under the bar, e.g. "6 of 8 tests passed".
  final List<String> facts;
}

class StudentDetail {
  factory StudentDetail.fromJson(Map<String, dynamic> j) {
    final d = J.map(j['dimensions']);
    final parts = <ScorePart>[];
    final quiz = J.map(J.map(d['quiz'])['metrics']);
    final marked = J.integer(quiz['quizzes_attempted']);
    final pending = J.integer(quiz['quizzes_pending_grading']);
    if (marked > 0 || pending > 0) {
      // Tests only waiting for marks have no score yet: shown as such, not as 0.
      parts.add(ScorePart('Tests', marked > 0 ? _num(J.map(d['quiz'])['score']) : null, [
        if (marked > 0)
          '${J.integer(quiz['quizzes_passed'])} of $marked passed · average ${_num(quiz['avg_score_pct']).round()}%',
        if (pending > 0) '$pending waiting for marks',
      ]));
    }
    final course = J.map(J.map(d['course'])['metrics']);
    if (J.integer(course['courses_enrolled']) > 0) {
      parts.add(ScorePart('Course progress', _num(J.map(d['course'])['score']), [
        '${J.integer(course['courses_completed'])} of ${J.integer(course['courses_enrolled'])} courses finished · ${_num(course['completion_avg_pct']).round()}% done on average',
      ]));
    }
    final att = J.map(J.map(d['attendance'])['metrics']);
    if (J.integer(att['sessions_total']) > 0) {
      parts.add(ScorePart('Attendance', _num(J.map(d['attendance'])['score']), [
        'Present ${J.integer(att['sessions_present'])} of ${J.integer(att['sessions_total'])} · late ${J.integer(att['sessions_late'])} · absent ${J.integer(att['sessions_absent'])}',
      ]));
    }
    final asg = J.map(J.map(d['assignment'])['metrics']);
    if (J.integer(asg['assignments_graded']) > 0) {
      parts.add(ScorePart('Assignments', _num(J.map(d['assignment'])['score']), [
        '${J.integer(asg['assignments_passed'])} of ${J.integer(asg['assignments_graded'])} passed · average ${_num(asg['avg_grade_pct']).round()}%',
      ]));
    }
    final online = J.map(J.map(d['online_engagement'])['metrics']);
    if (J.integer(online['total_days']) > 0) {
      parts.add(ScorePart('Daily activity', _num(J.map(d['online_engagement'])['score']), [
        'Active ${J.integer(online['active_days'])} of ${J.integer(online['total_days'])} days · ${(J.integer(online['avg_daily_seconds']) / 60).round()} min a day',
      ]));
    }
    final v = J.map(j['velocity']);
    return StudentDetail._(
      name: J.str(j['student_name']),
      email: J.str(j['student_email']),
      score: _num(j['overall_score']),
      risk: J.str(j['risk_level']),
      trend: J.strOrNull(v['trend']),
      ptsPerDay: _numOrNull(v['pts_per_day']),
      parts: parts,
      batches: [for (final b in J.list(j['batches'])) J.str(b['name'])],
      updatedAt: DateTime.tryParse(J.str(j['last_recalculated_at']))?.toLocal(),
    );
  }

  StudentDetail._({
    required this.name,
    required this.email,
    required this.score,
    required this.risk,
    required this.trend,
    required this.ptsPerDay,
    required this.parts,
    required this.batches,
    required this.updatedAt,
  });

  final String name, email, risk;
  final double score;
  final String? trend;
  final double? ptsPerDay;

  /// Only the parts the student has data for (an empty part is "not measured", not 0).
  final List<ScorePart> parts;
  final List<String> batches;
  final DateTime? updatedAt;
}

class TopicRow {
  TopicRow.fromJson(Map<String, dynamic> j)
      : subject = J.str(j['subject_name']),
        chapter = J.str(j['chapter_name']),
        topic = J.str(j['topic_name'], 'Topic'),
        attempted = J.integer(j['questions_attempted']),
        correct = J.integer(j['questions_correct']),
        rate = _num(j['correctness_rate_pct']),
        level = J.str(j['mastery_level']);

  final String subject, chapter, topic, level;
  final int attempted, correct;
  final double rate;
}

/// Weakest first: by mastery level, then by rate; topics never attempted last.
List<TopicRow> weakestFirst(List<TopicRow> topics) {
  const order = ['weak', 'developing', 'proficient', 'mastered', 'not_attempted'];
  int rank(TopicRow t) => order.contains(t.level) ? order.indexOf(t.level) : order.length;
  return [...topics]..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.rate.compareTo(b.rate);
    });
}

// ── Readiness and learning gaps (both rooted in an exam's syllabus) ────────

/// As the website: these need the exam syllabus (module.exams) and teaching or courses.
bool hasSyllabusLane(MeModel? me) =>
    me?.entitledModules != null &&
    me!.hasModule('module.exams') &&
    (me.hasModule('module.teaching') || me.hasModule('module.courses'));

class GapExam {
  GapExam.fromJson(Map<String, dynamic> j)
      : id = J.integer(j['exam_id']),
        name = J.str(j['exam_name']),
        topics = J.integer(j['topic_count']);
  final int id;
  final String name;

  /// Syllabus topics set up; an exam with none can't be scored.
  final int topics;
}

/// The exam the website opens on: the first with syllabus topics.
GapExam? firstScorable(List<GapExam> exams) => exams.where((e) => e.topics > 0).firstOrNull;

/// The website's readiness bands.
String readinessLabel(double s) => s >= 75 ? 'Exam ready' : s >= 55 ? 'Developing' : s >= 35 ? 'Needs work' : 'Not ready';

class Readiness {
  Readiness.fromJson(Map<String, dynamic> j)
      : ready = J.boolean(j['syllabus_ready']),
        score = _num(j['readiness_score']),
        coverage = _num(J.map(J.map(j['components'])['coverage'])['score']),
        attemptedTopics = J.integer(J.map(J.map(j['components'])['coverage'])['attempted_topics']),
        totalTopics = J.integer(J.map(J.map(j['components'])['coverage'])['total_topics']),
        mastery = _num(J.map(J.map(j['components'])['mastery'])['score']),
        levels = {
          for (final k in masteryLabels.keys)
            k: J.integer(J.map(J.map(J.map(j['components'])['mastery'])['distribution'])[k]),
        },
        consistency = _num(J.map(J.map(j['components'])['consistency'])['score']),
        quizzesUsed = J.integer(J.map(J.map(j['components'])['consistency'])['quizzes_used']),
        consistencyMeasured = J.boolean(J.map(J.map(j['components'])['consistency'])['data_sufficient']);

  /// False when the exam has no syllabus topics yet.
  final bool ready;
  final double score, coverage, mastery, consistency;
  final int attemptedTopics, totalTopics, quizzesUsed;

  /// Topics at each mastery level.
  final Map<String, int> levels;

  /// False: too few tests, so the server uses a neutral 50.
  final bool consistencyMeasured;
}

class GapTopic {
  GapTopic.fromJson(Map<String, dynamic> j)
      : topic = J.str(j['topic_name'], 'Topic'),
        where = [J.str(j['subject_name']), J.str(j['chapter_name'])].where((x) => x.isNotEmpty).join(' › '),
        rate = _numOrNull(j['correctness_rate_pct']),
        attempted = J.intOrNull(j['questions_attempted']);
  final String topic, where;
  final double? rate;
  final int? attempted;
}

class Gaps {
  Gaps.fromJson(Map<String, dynamic> j)
      : ready = J.boolean(j['syllabus_ready']),
        attemptedTopics = J.integer(J.map(j['coverage'])['attempted_topics']),
        totalTopics = J.integer(J.map(j['coverage'])['total_topics']),
        coveragePct = _num(J.map(j['coverage'])['coverage_pct']),
        critical = J.list(J.map(j['gaps'])['critical']).map(GapTopic.fromJson).toList(),
        high = J.list(J.map(j['gaps'])['high']).map(GapTopic.fromJson).toList(),
        moderate = J.list(J.map(j['gaps'])['moderate']).map(GapTopic.fromJson).toList();
  final bool ready;
  final int attemptedTopics, totalTopics;
  final double coveragePct;

  /// Never attempted · weak (0–40% right) · developing (40–60% right), as the website groups them.
  final List<GapTopic> critical, high, moderate;
}

class IntelligenceApi {
  IntelligenceApi(this._dio);
  final Dio _dio;
  static const _base = '/api/tenant/analytics';

  Future<CohortSummary> summary(String mode, {int? batchId}) async => CohortSummary.fromJson(J.map(J.map(
          (await _dio.get<Object?>('$_base/intelligence/summary', queryParameters: {'mode': mode, 'batch_id': ?batchId}))
              .data)['data']));

  /// One page (25) of the roster, lowest score first, and whether more follow.
  Future<({List<StudentRow> rows, bool more})> students(String mode, int page,
      {String? risk, String search = '', int? batchId}) async {
    final body = J.map((await _dio.get<Object?>('$_base/students', queryParameters: {
      'mode': mode,
      'page': page,
      'per_page': 25,
      'sort_by': 'overall_score',
      'sort_order': 'asc',
      'risk_level': ?risk,
      'batch_id': ?batchId,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    }))
        .data);
    final meta = J.map(body['meta']);
    return (
      rows: J.list(body['data']).map(StudentRow.fromJson).toList(),
      more: J.integer(meta['current_page']) < J.integer(meta['last_page']),
    );
  }

  Future<StudentDetail> student(int id) async =>
      StudentDetail.fromJson(J.map(J.map((await _dio.get<Object?>('$_base/students/$id')).data)['data']));

  /// Overall score by date, oldest first.
  Future<List<({DateTime date, double score})>> history(int id) async {
    final d = J.map(J.map((await _dio.get<Object?>('$_base/students/$id/history')).data)['data']);
    return [
      for (final p in J.list(d['history']))
        if (DateTime.tryParse(J.str(p['date'])) case final date?) (date: date, score: _num(p['overall_score'])),
    ]..sort((a, b) => a.date.compareTo(b.date));
  }

  Future<List<TopicRow>> topics(int id) async => J
      .list(J.map(J.map((await _dio.get<Object?>('$_base/students/$id/topics')).data)['data'])['topics'])
      .map(TopicRow.fromJson)
      .toList();

  /// The exams this student can be scored against, with their syllabus topic counts.
  Future<List<GapExam>> exams(int id) async =>
      J.list(J.map((await _dio.get<Object?>('$_base/students/$id/gaps/exams')).data)['data']).map(GapExam.fromJson).toList();

  Future<Readiness> readiness(int id, int examId) async => Readiness.fromJson(J.map(J.map(
      (await _dio.get<Object?>('$_base/students/$id/readiness', queryParameters: {'exam_id': examId})).data)['data']));

  Future<Gaps> gaps(int id, int examId) async => Gaps.fromJson(J.map(
      J.map((await _dio.get<Object?>('$_base/students/$id/gaps', queryParameters: {'exam_id': examId})).data)['data']));
}

final intelligenceApiProvider = Provider<IntelligenceApi>((ref) => IntelligenceApi(ref.read(studentDioProvider)));
