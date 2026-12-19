import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/teacher_standalone/more/intelligence/intelligence_data.dart';
import 'package:flutter_test/flutter_test.dart';

MeModel _staff({List<String> caps = const ['student_analytics.view'], List<String>? modules}) => MeModel(
      id: '1',
      firstName: 'Asha',
      lastName: 'K',
      email: 'asha@example.test',
      role: 'teacher',
      tenant: const MeTenantModel(id: 7, name: 'Academy', slug: 'academy', tenantCategory: 'edtech'),
      capabilities: caps,
      entitledModules: modules,
    );

// Shapes follow backend StudentAnalyticsController (summary, show, topics).
void main() {
  test('shown only with module.student_analytics and student_analytics.view; lane as the website', () {
    expect(canUseIntelligence(_staff(modules: ['module.student_analytics'])), isTrue);
    expect(canUseIntelligence(_staff(modules: [])), isFalse);
    expect(canUseIntelligence(_staff(caps: [], modules: ['module.student_analytics'])), isFalse);
    expect(canUseIntelligence(_staff()), isFalse); // no module list: hidden, not a 403
    expect(hasSyllabusLane(_staff()), isFalse);
    expect(defaultMode(_staff(modules: ['module.erp.student_attendance'])), 'offline');
    expect(defaultMode(_staff(modules: [])), 'online');
  });

  test('summary: at risk is critical + high; missing risk keys count as 0', () {
    final s = CohortSummary.fromJson({
      'total': 40,
      'risk': {'critical': 3, 'high': 5, 'low': 20},
      'areas': [
        {'key': 'tests', 'students': 30, 'average': 61.5},
        {'key': 'course', 'students': 0, 'average': null},
      ],
      'batches': [
        {'id': 1, 'name': 'NEET A', 'students': 20, 'at_risk': 6, 'average': 55},
      ],
    });
    expect(s.atRisk, 8);
    expect(s.risk['medium'], 0);
    expect(s.areas[1].average, isNull);
    expect(s.batches.single.name, 'NEET A');
  });

  test('student detail keeps only the parts with data, with plain facts', () {
    final d = StudentDetail.fromJson({
      'student_name': 'Ravi',
      'overall_score': 48.2,
      'risk_level': 'high',
      'velocity': {'trend': 'declining', 'pts_per_day': -0.4},
      'dimensions': {
        'quiz': {
          'score': 52,
          'metrics': {'quizzes_attempted': 8, 'quizzes_passed': 5, 'avg_score_pct': 51.6, 'quizzes_pending_grading': 1},
        },
        'course': {'score': 0, 'metrics': {'courses_enrolled': 0}},
        'attendance': {
          'score': 40,
          'metrics': {'sessions_total': 20, 'sessions_present': 12, 'sessions_late': 2, 'sessions_absent': 6},
        },
        'assignment': {'score': 0, 'metrics': {'assignments_graded': 0}},
        'online_engagement': {'score': 0, 'metrics': null},
      },
    });
    expect([for (final p in d.parts) p.label], ['Tests', 'Attendance']);
    expect(d.parts.first.facts, ['5 of 8 passed · average 52%', '1 waiting for marks']);
    expect(d.parts.last.facts.single, 'Present 12 of 20 · late 2 · absent 6');
    expect(d.trend, 'declining');
  });

  test('tests only waiting for marks have no score, not 0 of 0', () {
    final d = StudentDetail.fromJson({
      'dimensions': {
        'quiz': {'score': 0, 'metrics': {'quizzes_attempted': 0, 'quizzes_pending_grading': 2}},
      },
    });
    expect(d.parts.single.score, isNull);
    expect(d.parts.single.facts, ['2 waiting for marks']);
  });

  test('topics: weakest first, then lowest rate; not attempted last', () {
    TopicRow t(String name, String level, double rate) =>
        TopicRow.fromJson({'topic_name': name, 'mastery_level': level, 'correctness_rate_pct': rate});
    final sorted = weakestFirst([
      t('A', 'mastered', 95),
      t('B', 'not_attempted', 0),
      t('C', 'weak', 30),
      t('D', 'weak', 10),
      t('E', 'developing', 55),
    ]);
    expect([for (final x in sorted) x.topic], ['D', 'C', 'E', 'A', 'B']);
  });

  test('readiness and gaps: shown with module.exams and teaching/courses; first exam with topics', () {
    expect(hasSyllabusLane(_staff(modules: ['module.exams', 'module.courses'])), isTrue);
    expect(hasSyllabusLane(_staff(modules: ['module.exams'])), isFalse);
    expect(hasSyllabusLane(_staff(modules: ['module.teaching'])), isFalse);

    final exams = [
      GapExam.fromJson({'exam_id': 1, 'exam_name': 'JEE', 'topic_count': 0}),
      GapExam.fromJson({'exam_id': 2, 'exam_name': 'NEET', 'topic_count': 120}),
    ];
    expect(firstScorable(exams)?.name, 'NEET');
    expect(firstScorable(exams.take(1).toList()), isNull);

    expect(readinessLabel(80), 'Exam ready');
    expect(readinessLabel(60), 'Developing');
    expect(readinessLabel(40), 'Needs work');
    expect(readinessLabel(10), 'Not ready');
  });

  test('readiness and gaps parse the server shapes', () {
    final r = Readiness.fromJson({
      'syllabus_ready': true,
      'readiness_score': 58.4,
      'components': {
        'coverage': {'score': 40, 'attempted_topics': 48, 'total_topics': 120},
        'mastery': {
          'score': 61,
          'distribution': {'total': 120, 'mastered': 10, 'proficient': 20, 'developing': 10, 'weak': 8, 'not_attempted': 72},
        },
        'consistency': {'score': 50, 'quizzes_used': 1, 'data_sufficient': false},
      },
    });
    expect(r.score, 58.4);
    expect(r.levels['weak'], 8);
    expect(r.consistencyMeasured, isFalse);

    final g = Gaps.fromJson({
      'syllabus_ready': true,
      'coverage': {'total_topics': 120, 'attempted_topics': 48, 'coverage_pct': 40},
      'gaps': {
        'critical': [
          {'topic_name': 'Optics', 'subject_name': 'Physics', 'chapter_name': 'Light', 'correctness_rate_pct': null},
        ],
        'high': [
          {'topic_name': 'Cells', 'subject_name': 'Biology', 'chapter_name': '', 'correctness_rate_pct': 25},
        ],
        'moderate': [],
      },
    });
    expect(g.critical.single.where, 'Physics › Light');
    expect(g.critical.single.rate, isNull);
    expect(g.high.single.where, 'Biology');
    expect(g.moderate, isEmpty);
  });
}
