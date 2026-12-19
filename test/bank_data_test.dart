import 'dart:math';

import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/bank_data.dart';
import 'package:flutter_test/flutter_test.dart';

MeModel _teacher({List<String> caps = const ['quiz_bank.view'], List<String>? modules}) => MeModel(
      id: '1',
      firstName: 'Asha',
      lastName: 'K',
      email: 'asha@example.test',
      role: 'teacher',
      tenant: const MeTenantModel(id: 7, name: 'Academy', slug: 'academy', tenantCategory: 'edtech'),
      capabilities: caps,
      entitledModules: modules,
    );

void main() {
  test('bank is offered as on the website: module + quiz_bank.view, quiz not live', () {
    final ok = _teacher(modules: ['feature.quiz.question_bank']);
    expect(canUseBank(ok, 'draft'), isTrue);
    expect(canUseBank(ok, 'active'), isFalse);
    expect(canUseBank(_teacher(modules: []), 'draft'), isFalse);
    expect(canUseBank(_teacher(caps: [], modules: ['feature.quiz.question_bank']), 'draft'), isFalse);
    expect(canUseBank(null, 'draft'), isFalse);
    expect(canUseBank(_teacher(), 'draft'), isFalse); // no module list: hidden, not a 403
  });

  test('filters send only what is set, always published, 100 a page', () {
    expect(const BankFilter().query, {'status': 'published', 'per_page': 100});
    expect(const BankFilter(examId: 1, subjectId: 2, chapterId: 3, difficulty: 'hard', search: ' cell ').query, {
      'status': 'published',
      'per_page': 100,
      'exam_id': 1,
      'subject_id': 2,
      'chapter_id': 3,
      'difficulty': 'hard',
      'search': 'cell',
    });
  });

  test('auto-pick ticks the asked number, or all when fewer match', () {
    final ids = List.generate(30, (i) => i);
    final picked = autoPick(ids, 10, Random(1));
    expect(picked.length, 10);
    expect(ids.toSet().containsAll(picked), isTrue);
    expect(autoPick([1, 2, 3], 10), {1, 2, 3});
    expect(autoPick([1, 2, 3], 0).length, 1);
  });

  test('bank row reads difficulty and marks', () {
    final q = BankQuestion.fromJson({'id': 5, 'title': 'Q', 'type': 'multiple', 'difficulty_level': 'easy', 'grade': '2.00'});
    expect(q.difficulty, 'Easy');
    expect(q.marks, 2);
    expect(BankQuestion.fromJson({'id': 6, 'difficulty_level': null}).difficulty, isNull);
    expect(q.isLibrary, isFalse);
    expect(BankQuestion.fromJson({'id': 7, 'is_library': true}).isLibrary, isTrue);
  });
}
