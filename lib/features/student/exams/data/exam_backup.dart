import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:path_provider/path_provider.dart';

// Ported from edufill-app/lib/features/tests/exam_backup.dart.

/// What the phone holds of one attempt: the on-screen answers and typed written answers, and which
/// of them the server has not confirmed yet ("pending").
class ExamBackupData {
  ExamBackupData({
    required this.answers,
    required this.answersPending,
    required this.written,
    required this.writtenPending,
  });

  factory ExamBackupData.fromJson(Map<String, dynamic> j) => ExamBackupData(
        answers: {
          for (final e in (j['answers'] as Map? ?? const {}).entries)
            if (int.tryParse('${e.key}') != null && e.value != null) int.parse('${e.key}'): e.value as Object,
        },
        answersPending: j['answers_pending'] == true,
        written: {
          for (final e in (j['written'] as Map? ?? const {}).entries)
            if (int.tryParse('${e.key}') != null && e.value is String) int.parse('${e.key}'): e.value as String,
        },
        writtenPending: {for (final id in (j['written_pending'] as List? ?? const [])) if (id is int) id},
      );

  /// In the website's answer format, as the draft endpoint takes them.
  final Map<int, Object> answers;
  final bool answersPending;
  final Map<int, String> written;
  final Set<int> writtenPending;

  bool get pending => answersPending || writtenPending.isNotEmpty;

  Map<String, Object> toJson() => {
        'answers': {for (final e in answers.entries) '${e.key}': e.value},
        'answers_pending': answersPending,
        'written': {for (final e in written.entries) '${e.key}': e.value},
        'written_pending': writtenPending.toList(),
      };
}

/// A copy on the phone of answers the server has not confirmed, one file per attempt in the app's
/// private storage. It survives no internet, the app being closed and the phone dying; the attempt
/// screen sends it on its next open, and it is deleted once the paper is handed in.
class ExamBackup {
  ExamBackup({Future<Directory> Function()? root, String Function()? owner})
      : _rootOf = root ?? _defaultRoot,
        _owner = owner ?? (() => '');

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/exam_backup');

  final Future<Directory> Function() _rootOf;

  /// The signed-in account (institute + user). Result ids are only unique inside one institute,
  /// and a copy kept past a session expiry must never reach another student's attempt.
  final String Function() _owner;

  /// Writes and deletes run one after another, so an older copy never lands over a newer one.
  Future<void> _queue = Future.value();

  Future<File> _file(int resultId) async {
    final owner = _owner();
    return File('${(await _rootOf()).path}/${owner.isEmpty ? '' : '$owner/'}$resultId.json');
  }

  Future<ExamBackupData?> read(int resultId) async {
    await _queue;
    try {
      final f = await _file(resultId);
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map ? ExamBackupData.fromJson(j.cast<String, dynamic>()) : null;
    } on Object {
      return null; // unreadable copy: the server's draft is used
    }
  }

  /// Nothing pending: the file is removed rather than kept.
  Future<void> write(int resultId, ExamBackupData data) => _then(() async {
        final f = await _file(resultId);
        if (!data.pending) {
          if (await f.exists()) await f.delete();
          return;
        }
        await f.parent.create(recursive: true);
        // Whole file or nothing: a phone dying mid-write leaves the previous copy.
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode(data.toJson()), flush: true);
        await tmp.rename(f.path);
      });

  Future<void> clear(int resultId) => _then(() async {
        final f = await _file(resultId);
        if (await f.exists()) await f.delete();
      });

  /// Signing out: the next student on this phone must not inherit unsent answers.
  Future<void> clearAll() => _then(() async {
        final root = await _rootOf();
        if (await root.exists()) await root.delete(recursive: true);
      });

  Future<void> _then(Future<void> Function() step) {
    final next = _queue.then((_) async {
      try {
        await step();
      } on Object {
        // Storage full or blocked: the server copy still stands.
      }
    });
    _queue = next;
    return next;
  }
}

final examBackupProvider = Provider<ExamBackup>(
  (ref) => ExamBackup(
    owner: () {
      final me = ref.read(currentMeProvider);
      return me == null ? 'signed_out' : '${me.tenant.slug}_${me.id}';
    },
  ),
);
