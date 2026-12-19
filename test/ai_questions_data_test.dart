import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/ai_questions_data.dart';
import 'package:flutter_test/flutter_test.dart';

MeModel _teacher({List<String> caps = const ['ai:generate_questions'], List<String>? modules}) => MeModel(
      id: '1',
      firstName: 'Asha',
      lastName: 'K',
      email: 'asha@example.test',
      role: 'teacher',
      tenant: const MeTenantModel(id: 7, name: 'Academy', slug: 'academy', tenantCategory: 'edtech'),
      capabilities: caps,
      entitledModules: modules,
    );

const _modules = ['feature.ai.question_generation', 'feature.quiz.course_bound'];

void main() {
  test('AI is offered as on the website: both modules, the capability, a draft or inactive quiz', () {
    expect(canUseAi(_teacher(modules: _modules), 'draft'), isTrue);
    expect(canUseAi(_teacher(modules: _modules), 'inactive'), isTrue);
    expect(canUseAi(_teacher(modules: _modules), 'active'), isFalse);
    expect(canUseAi(_teacher(modules: ['feature.ai.question_generation']), 'draft'), isFalse);
    expect(canUseAi(_teacher(caps: [], modules: _modules), 'draft'), isFalse);
    expect(canUseAi(null, 'draft'), isFalse);
    expect(canUseAi(_teacher(), 'draft'), isFalse); // no module list: hidden, not a 403
  });

  test('the request matches the server: source type, trimmed text, 1–20, MCQ', () {
    expect(aiJobBody(topic: true, source: ' Cells ', count: 10), {
      'source_type': 'topic_name',
      'source_content': 'Cells',
      'requested_count': 10,
      'question_mix': 'mcq',
    });
    expect(aiJobBody(topic: false, source: 'x', count: 50)['source_type'], 'text_paste');
    expect(aiJobBody(topic: false, source: 'x', count: 50)['requested_count'], 20);
  });

  test('job is done only when finished; a draft reads its options and 0-based answer', () {
    expect(AiJob.fromJson({'status': 'processing'}).done, isFalse);
    expect(AiJob.fromJson({'status': 'completed', 'questions_generated': 5}).made, 5);
    expect(AiJob.fromJson({'status': 'failed', 'error_message': 'No credits'}).done, isTrue);

    final d = AiDraft.fromJson({
      'id': 3,
      'question_text': 'Powerhouse of the cell?',
      'option_a': 'Nucleus',
      'option_b': 'Mitochondria',
      'option_c': 'Ribosome',
      'option_d': 'Golgi',
      'correct_option_index': 1,
      'difficulty': 'easy',
      'question_type': 'mcq',
    });
    expect(d.options[d.correct], 'Mitochondria');
    expect(d.written, isFalse);
    expect(AiDraft.fromJson({'id': 4, 'question_type': 'descriptive'}).written, isTrue);
  });
}
