import 'dart:io';

import 'package:edveo/features/student/exams/data/exam_backup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late ExamBackup backup;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('exam_backup_test');
    backup = ExamBackup(root: () async => Directory('${dir.path}/exam_backup'));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  ExamBackupData data({bool answersPending = true, Set<int> writtenPending = const {}}) => ExamBackupData(
        answers: {1: 7, 2: {'3': true}},
        answersPending: answersPending,
        written: {for (final id in writtenPending) id: 'Newton'},
        writtenPending: writtenPending,
      );

  test('keeps unsent answers and reads them back in the same shape', () async {
    await backup.write(5, data(writtenPending: {9}));
    final kept = (await backup.read(5))!;
    expect(kept.pending, isTrue);
    expect(kept.answers, {1: 7, 2: {'3': true}});
    expect(kept.written, {9: 'Newton'});
    expect(kept.writtenPending, {9});
  });

  test('nothing pending removes the copy; clearAll wipes every attempt', () async {
    await backup.write(5, data());
    await backup.write(5, data(answersPending: false));
    expect(await backup.read(5), isNull);

    await backup.write(6, data());
    await backup.write(7, data());
    await backup.clearAll();
    expect(await backup.read(6), isNull);
    expect(await backup.read(7), isNull);
  });

  test("another account never reads this account's copy", () async {
    var owner = 'acad_1';
    final shared = ExamBackup(root: () async => Directory('${dir.path}/exam_backup'), owner: () => owner);
    await shared.write(5, data());
    owner = 'other_2';
    expect(await shared.read(5), isNull);
    owner = 'acad_1';
    expect(await shared.read(5), isNotNull);
  });

  test('a broken file falls back to the server draft', () async {
    await Directory('${dir.path}/exam_backup').create();
    File('${dir.path}/exam_backup/8.json').writeAsStringSync('{not json');
    expect(await backup.read(8), isNull);
  });
}
