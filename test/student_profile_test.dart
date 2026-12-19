import 'package:edveo/features/student/profile/student_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';

// Shape follows backend GetStudentProfileUseCase.
void main() {
  test('profile reads user, batch and stats, with no batch or score', () {
    final p = StudentProfile.fromJson({
      'user': {'first_name': 'anu', 'last_name': 'Mary Joseph', 'email': 'a@x.in', 'phone': null, 'avatar_url': null},
      'batch': null,
      'stats': {'day_streak': 3, 'courses_enrolled': '2', 'avg_score_pct': null, 'certificates_earned': 0},
    });
    expect(p.fullName, 'anu Mary Joseph');
    expect(p.initials, 'AM');
    expect(p.phone, isNull);
    expect(p.batch, isNull);
    expect(p.courses, 2);
    expect(p.avgScore, isNull);
  });
}
