import 'package:dio/dio.dart';
import 'package:edveo/features/teacher_standalone/more/study_plan/teacher_study_plan_screen.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _err(int status, Map<String, dynamic> body) {
  final req = RequestOptions(path: '/x');
  return DioException(requestOptions: req, response: Response(requestOptions: req, statusCode: status, data: body));
}

void main() {
  test('a newer draft behind a running plan is flagged; a draft on its own is not', () {
    final running = readPlans({
      'current': {'id': 5, 'status': 'active', 'title': 'Old'},
      'history': [
        {'id': 6, 'status': 'draft', 'title': 'New'},
        {'id': 5, 'status': 'active', 'title': 'Old'},
      ],
    });
    expect(running.plan!.id, 5);
    expect(running.waitingDraft, 'New');
    expect(running.waitingDraftId, 6);

    final draftOnly = readPlans({
      'current': {'id': 6, 'status': 'draft', 'title': 'New'},
      'history': [
        {'id': 6, 'status': 'draft', 'title': 'New'},
      ],
    });
    expect(draftOnly.plan!.status, 'draft');
    expect(draftOnly.waitingDraft, isNull);

    expect(readPlans({'current': null, 'history': []}).plan, isNull);
  });

  test('writing failures read like the website', () {
    expect(studyPlanFailure(_err(429, {})), contains("month's allowed"));
    expect(studyPlanFailure(_err(402, {})), contains('AI credits'));
    expect(
      studyPlanFailure(_err(422, {'error': {'code': 'InsufficientMasteryEvidenceException'}})),
      contains('Not enough results'),
    );
    expect(studyPlanFailure(_err(500, {'errors': {'code': 'ai_malformed_response'}})), contains('unusable'));
    // A slow AI is not a dead network: the draft may still arrive, so don't invite a second paid write.
    expect(
      studyPlanFailure(DioException(requestOptions: RequestOptions(path: '/x'), type: DioExceptionType.receiveTimeout)),
      contains('may still be writing'),
    );
  });
}
