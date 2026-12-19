import 'package:edveo/features/student_home/presentation/widgets/next_class_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('next class countdown covers soon, later, live and over', () {
    final now = DateTime(2026, 12, 12, 10, 0);
    String at(DateTime start, [int? minutes = 60]) => nextClassCountdown(start, minutes, now);

    expect(at(now.add(const Duration(seconds: 30))), 'Starting now');
    expect(at(now.add(const Duration(minutes: 25))), 'In 25 min');
    expect(at(now.add(const Duration(hours: 3, minutes: 10))), 'In 3h 10m');
    expect(at(DateTime(2026, 12, 13, 16, 0)), 'Tomorrow 4:00 PM');
    expect(at(DateTime(2026, 12, 15, 16, 0)), 'Tue 15 Dec, 4:00 PM');
    expect(at(now.subtract(const Duration(minutes: 20))), 'Live now');
    // A 60-minute class that started 5 hours ago is over, whatever the server says.
    expect(at(now.subtract(const Duration(hours: 5))), 'Ended');
    // No length given: treated as an hour.
    expect(at(now.subtract(const Duration(minutes: 90)), null), 'Ended');
  });
}
