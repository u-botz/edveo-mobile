import 'package:edveo/features/quizzes/data/repositories/quiz_repository.dart';
import 'package:flutter_test/flutter_test.dart';

// Follows backend QuizStatus::ALLOWED_TRANSITIONS.
void main() {
  test('each status offers only the moves the server allows', () {
    expect(quizActions('draft'), [QuizAction.edit, QuizAction.publish, QuizAction.duplicate]);
    expect(quizActions('inactive'), [QuizAction.edit, QuizAction.publish, QuizAction.duplicate]);
    expect(quizActions('active'), [QuizAction.edit, QuizAction.unpublish, QuizAction.close, QuizAction.duplicate]);
    expect(quizActions('closed'), [QuizAction.edit, QuizAction.reopen, QuizAction.duplicate]);
    expect(quizActions('archived'), isEmpty);
  });

  test('status moves send the status the server expects', () {
    expect(QuizAction.publish.status, 'active');
    expect(QuizAction.reopen.status, 'active');
    expect(QuizAction.unpublish.status, 'inactive');
    expect(QuizAction.close.status, isNull); // its own route
    expect(QuizAction.duplicate.status, isNull);
  });
}
