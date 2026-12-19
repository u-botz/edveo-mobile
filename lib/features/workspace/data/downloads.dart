import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/links.dart';
import 'download_api.dart';
import '../../student/courses/data/course_detail_data.dart' show J;
import '../../auth/presentation/me_providers.dart';
import '../../student/courses/presentation/lesson_video.dart';

/// How long a download plays before the app must check, online, that the student still has the
/// course. The website's phone app (frontend/features/native/lib/offline-lessons.ts) uses 7 days.
const offlineLifetime = Duration(days: 7);

/// More segments than this is not a lesson (about 6 hours at Bunny's 6 s segments).
const _maxSegments = 4000;

String downloadKey(int courseId, int lessonId) => '$courseId-$lessonId';

/// A lesson saved on this phone, playable without internet.
class DownloadRecord {
  const DownloadRecord({
    required this.courseId,
    required this.chapterId,
    required this.lessonId,
    required this.title,
    this.chapterTitle,
    this.watermark,
    required this.file,
    required this.bytes,
    required this.quality,
    required this.downloadedAt,
    required this.checkedAt,
  });

  factory DownloadRecord.fromJson(Map<String, dynamic> j) => DownloadRecord(
    courseId: J.integer(j['course_id']),
    chapterId: J.integer(j['chapter_id']),
    lessonId: J.integer(j['lesson_id']),
    title: J.str(j['title'], 'Lesson'),
    chapterTitle: J.strOrNull(j['chapter_title']),
    watermark: J.strOrNull(j['watermark']),
    file: J.str(j['file']),
    bytes: J.integer(j['bytes']),
    quality: J.str(j['quality']),
    downloadedAt:
        DateTime.tryParse(J.str(j['downloaded_at'])) ?? DateTime(2000),
    checkedAt: DateTime.tryParse(J.str(j['checked_at'])) ?? DateTime(2000),
  );

  final int courseId;
  final int chapterId;
  final int lessonId;
  final String title;
  final String? chapterTitle;

  /// The student's own watermark from the token call, kept so it still shows offline.
  final String? watermark;

  /// The playlist (`index.m3u8`) or `video.mp4`, inside this lesson's folder.
  final String file;
  final int bytes;
  final String quality;
  final DateTime downloadedAt;

  /// Last time the server said this student may still watch it.
  final DateTime checkedAt;

  String get key => downloadKey(courseId, lessonId);
  String get filesPath => lessonFilesPath(courseId, chapterId, lessonId);
  DateTime get expiresAt => checkedAt.add(offlineLifetime);
  bool get playable => DateTime.now().isBefore(expiresAt);

  DownloadRecord checked(DateTime at) => DownloadRecord(
    courseId: courseId,
    chapterId: chapterId,
    lessonId: lessonId,
    title: title,
    chapterTitle: chapterTitle,
    watermark: watermark,
    file: file,
    bytes: bytes,
    quality: quality,
    downloadedAt: downloadedAt,
    checkedAt: at,
  );

  Map<String, Object?> toJson() => {
    'course_id': courseId,
    'chapter_id': chapterId,
    'lesson_id': lessonId,
    'title': title,
    'chapter_title': chapterTitle,
    'watermark': watermark,
    'file': file,
    'bytes': bytes,
    'quality': quality,
    'downloaded_at': downloadedAt.toIso8601String(),
    'checked_at': checkedAt.toIso8601String(),
  };
}

/// Why a download failed, in words for the student.
class DownloadError implements Exception {
  const DownloadError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloaded lessons, kept in the app's private storage (not the gallery or Files), for the one
/// student signed in. Account-specific folders keep other accounts from opening these files.
///
/// Android only: the iPhone player can't play a saved HLS stream from a file.
class Downloads extends ChangeNotifier {
  Downloads({Future<Directory> Function()? root, Dio? media})
    : _rootOf = root ?? _defaultRoot,
      _media =
          media ??
          Dio(
            BaseOptions(
              headers: const {},
              connectTimeout: const Duration(seconds: 20),
              // Without it a stalled connection never errors and the download sits at one percentage.
              receiveTimeout: const Duration(seconds: 30),
            ),
          )..interceptors.add(mediaHeadersInterceptor);

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/downloads');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  final Future<Directory> Function() _rootOf;

  /// Never the Api's Dio: that one would send the student's bearer token to the video CDN.
  final Dio _media;

  final Map<String, DownloadRecord> _lessons = {};
  String? _owner;

  /// Watch reports made with no internet: `{path, body}`, sent once the phone is back online.
  final List<Map<String, dynamic>> _pending = [];

  /// key → 0..1 while that lesson downloads.
  final Map<String, double> progress = {};
  final Map<String, CancelToken> _jobs = {};
  Future<void>? _loading;
  Future<void>? _sending;
  Future<void>? _checking;
  bool _loaded = false;
  String? _rootPath;

  /// The latest phone time seen, kept so that setting the clock back can't stretch the 7 days.
  DateTime _lastSeen = DateTime(2000);

  Future<void> ready() => _loading ??= _load();

  /// False while the phone's clock reads earlier than a time already seen (an hour's slack for
  /// clock corrections): downloads stay shut until the clock catches up or the server is reached.
  /// shortcut: a clock set back before the student first opens the app offline isn't caught;
  /// needs a server-signed time if that matters.
  bool get clockTrusted {
    final now = DateTime.now();
    if (now.isAfter(_lastSeen)) {
      final moved = now.difference(_lastSeen) > const Duration(minutes: 10);
      _lastSeen = now;
      if (moved && _loaded) unawaited(_save());
      return true;
    }
    return !now.isBefore(_lastSeen.subtract(const Duration(hours: 1)));
  }

  /// The download is within its 7 days, by a clock that hasn't been turned back.
  bool canPlay(DownloadRecord r) => r.playable && clockTrusted;

  List<DownloadRecord> get lessons =>
      _lessons.values.toList()
        ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
  int get totalBytes => _lessons.values.fold(0, (sum, r) => sum + r.bytes);
  DownloadRecord? find(int courseId, int lessonId) =>
      _lessons[downloadKey(courseId, lessonId)];

  /// The file to play, or null when there is none or its 7 days are up.
  String? playablePath(int courseId, int lessonId) {
    final r = find(courseId, lessonId);
    return r != null && canPlay(r) && _rootPath != null
        ? '$_rootPath/${r.key}/${r.file}'
        : null;
  }

  /// The choices for a lesson's video, best first: its HLS renditions, or the one MP4.
  Future<List<VideoQuality>> qualities(String url) async {
    if (!url.contains('.m3u8')) return [VideoQuality('Original', url, 0)];
    try {
      final text =
          (await _media.get<String>(
            url,
            options: Options(responseType: ResponseType.plain),
          )).data ??
          '';
      final found = parseHlsVariants(text, Uri.parse(url));
      return found.isEmpty ? [VideoQuality('Original', url, 0)] : found;
    } on DioException catch (e) {
      throw _error(e);
    }
  }

  Future<void> download({
    required Api api,
    required int courseId,
    required int chapterId,
    required int lessonId,
    required String title,
    String? chapterTitle,
    required VideoQuality quality,

    /// A freshly signed playback URL (the lesson fetched again). The signed link lasts an hour at
    /// most, so a long download renews it when the CDN starts refusing it.
    Future<String?> Function()? resign,
  }) async {
    await ready();
    final key = downloadKey(courseId, lessonId);
    if (_jobs.containsKey(key)) return;
    final cancel = _jobs[key] = CancelToken();
    progress[key] = 0;
    notifyListeners();
    final rootPath = (await _rootOf()).path;
    // Into a side folder: a copy already on the phone stays whole until the new one is complete.
    final dir = Directory('$rootPath/$key.part');
    // The chosen rendition again, under a freshly signed link.
    Future<String?> renewed() async {
      final master = await resign?.call();
      if (master == null) return null;
      if (!master.contains('.m3u8')) return master;
      final options = await qualities(master);
      return (options.where((q) => q.label == quality.label).firstOrNull ??
              (options.length == 1 ? options.single : null))
          ?.url;
    }

    try {
      // The access check, and the watermark: the same call the player makes before playing.
      final token = J.map(
        await api.get(
          '${lessonFilesPath(courseId, chapterId, lessonId)}/token',
        ),
      );
      if (dir.existsSync()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final file = quality.url.contains('.m3u8')
          ? await _downloadHls(
              quality.url,
              dir,
              key,
              cancel,
              resign == null ? null : renewed,
            )
          : await _downloadFile(quality.url, dir, key, cancel);
      var bytes = 0;
      await for (final f in dir.list()) {
        if (f is File) bytes += await f.length();
      }
      final done = Directory('$rootPath/$key');
      if (done.existsSync()) await done.delete(recursive: true);
      await dir.rename(done.path);
      final now = DateTime.now();
      _lastSeen = now;
      _lessons[key] = DownloadRecord(
        courseId: courseId,
        chapterId: chapterId,
        lessonId: lessonId,
        title: title,
        chapterTitle: chapterTitle,
        watermark: J.strOrNull(J.map(token['watermark'])['text']),
        file: file,
        bytes: bytes,
        quality: quality.label,
        downloadedAt: now,
        checkedAt: now,
      );
      await _save();
    } catch (e) {
      if (dir.existsSync()) await dir.delete(recursive: true);
      if (e is DioException && CancelToken.isCancel(e)) {
        return; // the student cancelled
      }
      throw switch (e) {
        ApiError() => DownloadError(e.message),
        DioException() => _error(e),
        // ENOSPC is 28 on Android (Linux); other file errors aren't about space.
        FileSystemException(osError: OSError(errorCode: 28)) =>
          const DownloadError('Not enough space on the phone for this lesson.'),
        FileSystemException() => const DownloadError(
          "Couldn't save this lesson on the phone. Try again.",
        ),
        DownloadError() => e,
        _ => const DownloadError("Couldn't download this lesson. Try again."),
      };
    } finally {
      _jobs.remove(key);
      progress.remove(key);
      notifyListeners();
    }
  }

  void cancel(int courseId, int lessonId) =>
      _jobs[downloadKey(courseId, lessonId)]?.cancel();

  Future<String> _downloadFile(
    String url,
    Directory dir,
    String key,
    CancelToken cancel,
  ) async {
    await _media.download(
      url,
      '${dir.path}/video.mp4',
      cancelToken: cancel,
      onReceiveProgress: (got, total) {
        if (total > 0) _progress(key, got / total);
      },
    );
    return 'video.mp4';
  }

  /// One rendition's media playlist: every segment saved, and the playlist rewritten to them.
  /// [renewed] gives the same rendition under a new signed link once the old one is refused.
  Future<String> _downloadHls(
    String url,
    Directory dir,
    String key,
    CancelToken cancel,
    Future<String?> Function()? renewed,
  ) async {
    Future<({String playlist, List<({String url, String name})> files})> load(
      String u,
    ) async {
      final text =
          (await _media.get<String>(
            u,
            options: Options(responseType: ResponseType.plain),
            cancelToken: cancel,
          )).data ??
          '';
      return localHlsPlaylist(text, Uri.parse(u));
    }

    var local = await load(url);
    var renewals = 0;
    for (var i = 0; i < local.files.length;) {
      try {
        // Four at a time: much faster than one by one, gentle enough on a phone connection.
        await Future.wait(
          local.files
              .skip(i)
              .take(4)
              .map((f) => _fetch(f.url, '${dir.path}/${f.name}', cancel)),
        );
      } on DioException catch (e) {
        // The link expired mid-download: carry on from this batch under a new one. A few renewals
        // at most, so a link the CDN refuses for another reason still fails.
        if (e.response?.statusCode != 403 || renewals >= 5) rethrow;
        final fresh = await renewed?.call();
        if (fresh == null) rethrow;
        renewals++;
        final next = await load(fresh);
        // Local names follow the segment order, so the new list must be the same video.
        if (next.files.length != local.files.length) {
          throw const DownloadError(
            'This video changed while downloading. Try again.',
          );
        }
        local = next;
        continue;
      }
      i += 4;
      _progress(key, min(1, i / local.files.length));
    }
    await File('${dir.path}/index.m3u8').writeAsString(local.playlist);
    return 'index.m3u8';
  }

  /// One file, tried once more after a dropped or stalled connection.
  Future<void> _fetch(String url, String path, CancelToken cancel) async {
    for (var attempt = 0; ; attempt++) {
      try {
        await _media.download(url, path, cancelToken: cancel);
        return;
      } on DioException catch (e) {
        final flaky =
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.connectionError;
        if (!flaky || attempt >= 1) rethrow;
      }
    }
  }

  void _progress(String key, double value) {
    progress[key] = value;
    notifyListeners();
  }

  Future<void> remove(int courseId, int lessonId) async {
    await ready();
    final key = downloadKey(courseId, lessonId);
    final dir = Directory('${(await _rootOf()).path}/$key');
    if (dir.existsSync()) await dir.delete(recursive: true);
    _lessons.remove(key);
    await _save();
    notifyListeners();
  }

  /// Online: asks the server whether each download is still the student's, and gives it another
  /// 7 days. A lesson they lost access to is deleted. Checked at most once a day per lesson.
  /// Sign-in and the Downloads screen both start one; the second joins the first.
  Future<void> recheck(Api api) =>
      _checking ??= _recheck(api).whenComplete(() => _checking = null);

  Future<void> _recheck(Api api) async {
    await ready();
    for (final r in _lessons.values.toList()) {
      // A clock turned back is not trusted: check with the server even if checked "today".
      if (clockTrusted &&
          DateTime.now().difference(r.checkedAt) < const Duration(days: 1)) {
        continue;
      }
      try {
        await api.get('${r.filesPath}/token');
        // The server answered, so the phone is online and the time is as good as it gets.
        _lastSeen = DateTime.now();
        _lessons[r.key] = r.checked(_lastSeen);
      } on ApiError catch (e) {
        if (e.statusCode == null) break; // no internet: later
        if (e.statusCode == 403 || e.statusCode == 404) {
          await remove(r.courseId, r.lessonId);
        }
      }
    }
    await _save();
    notifyListeners();
  }

  /// A watch report that couldn't be sent: kept for [sendQueuedReports].
  void queueReport(String path, Map<String, Object> body) {
    if (path.isEmpty || _pending.length >= 500) return;
    _pending.add({'path': path, 'body': body});
    unawaited(_save());
  }

  /// Sends watching done offline, each with a fresh watch token. Stops at the first sign of no
  /// internet; a report the server refuses is dropped rather than retried forever.
  /// Two runs at once would send the first report twice and drop the next, so a second call
  /// joins the run in progress.
  Future<void> sendQueuedReports(Api api) =>
      _sending ??= _sendQueued(api).whenComplete(() => _sending = null);

  Future<void> _sendQueued(Api api) async {
    await ready();
    if (_pending.isEmpty) return;
    final tokens = <String, String>{};
    while (_pending.isNotEmpty) {
      final item = _pending.first;
      final path = item['path'] as String;
      try {
        final token = tokens[path] ??= J.str(
          J.map(await api.get('$path/token'))['token'],
        );
        await api.post(
          '$path/heartbeat',
          body: {
            ...(item['body'] as Map).cast<String, Object?>(),
            'token': token,
          },
        );
      } on ApiError catch (e) {
        if (e.statusCode == null) break;
      }
      _pending.removeAt(0);
    }
    await _save();
  }

  /// Downloads belong to one student: a different one signing in on this phone starts empty.
  Future<void> claim(String userId) async {
    await ready();
    if (_owner == userId) return;
    if (_owner != null) await clear();
    _owner = userId;
    await _save();
  }

  /// Signing out removes every download from the phone.
  Future<void> clear() async {
    await ready();
    for (final job in _jobs.values) {
      job.cancel();
    }
    final root = await _rootOf();
    if (root.existsSync()) await root.delete(recursive: true);
    _lessons.clear();
    _pending.clear();
    _owner = null;
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      final root = await _rootOf();
      _rootPath = root.path;
      final catalog = File('${root.path}/catalog.json');
      if (catalog.existsSync()) {
        try {
          final j = J.map(jsonDecode(await catalog.readAsString()));
          _owner = J.strOrNull(j['owner']);
          for (final r in J.list(j['lessons']).map(DownloadRecord.fromJson)) {
            _lessons[r.key] = r;
          }
          _pending.addAll(J.list(j['pending']));
          _lastSeen = DateTime.tryParse(J.str(j['last_seen'])) ?? _lastSeen;
        } on Object {
          // A damaged catalog: start empty rather than not at all.
        }
      }
      // A folder with no record is a download cut off by the app being closed: free its space.
      if (root.existsSync()) {
        await for (final e in root.list()) {
          if (e is Directory &&
              !_lessons.containsKey(
                e.path.split(Platform.pathSeparator).last,
              )) {
            await e.delete(recursive: true);
          }
        }
      }
    } on Object {
      // The folder can't be read: start empty rather than not at all.
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> _save() async {
    final root = await _rootOf();
    await root.create(recursive: true);
    await File('${root.path}/catalog.json').writeAsString(
      jsonEncode({
        'owner': _owner,
        'lessons': [for (final r in _lessons.values) r.toJson()],
        'pending': _pending,
        'last_seen': _lastSeen.toIso8601String(),
      }),
    );
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final job in _jobs.values) {
      job.cancel('Account or download view closed');
    }
    _media.close(force: true);
    super.dispose();
  }

  static DownloadError _error(DioException e) => DownloadError(switch (e.type) {
    DioExceptionType.connectionError => 'No internet connection.',
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout => 'The connection is too slow. Try again.',
    _ =>
      e.response?.statusCode == 403
          ? 'This video link has expired. Open the lesson again.'
          : "Couldn't download this lesson. Try again.",
  });
}

/// A media playlist made to play from local files: every segment (and the init segment) gets a
/// short local name. Refuses encrypted streams, whose keys would still need the internet.
({String playlist, List<({String url, String name})> files}) localHlsPlaylist(
  String text,
  Uri base,
) {
  if (RegExp(r'#EXT-X-KEY:[^\n]*METHOD=(?!NONE)').hasMatch(text)) {
    throw const DownloadError(
      "This video is protected and can't be downloaded.",
    );
  }
  final files = <({String url, String name})>[];
  final out = <String>[];
  String ext(String uri) {
    final path = Uri.parse(uri).path;
    final dot = path.lastIndexOf('.');
    return dot > path.lastIndexOf('/') ? path.substring(dot) : '.ts';
  }

  // One local file per distinct URI: a byte-range playlist names the same file on every segment,
  // and #EXT-X-BYTERANGE (kept as is) picks the part of it.
  final names = <String, String>{};
  String nameFor(String uri, String fresh) {
    final url = base.resolve(uri).toString();
    return names[url] ??= () {
      files.add((url: url, name: fresh));
      return fresh;
    }();
  }

  for (final raw in text.split('\n')) {
    final line = raw.trim();
    final map = line.startsWith('#EXT-X-MAP:')
        ? RegExp(r'URI="([^"]+)"').firstMatch(line)
        : null;
    if (map != null) {
      out.add(
        line.replaceFirst(
          map[1]!,
          nameFor(
            map[1]!,
            'init${files.isEmpty ? '' : files.length}${ext(map[1]!)}',
          ),
        ),
      );
    } else if (line.isEmpty || line.startsWith('#')) {
      out.add(line);
    } else {
      out.add(nameFor(line, 's${files.length}${ext(line)}'));
    }
  }
  if (files.isEmpty) {
    throw const DownloadError("This video can't be downloaded.");
  }
  if (files.length > _maxSegments) {
    throw const DownloadError('This video is too long to download.');
  }
  return (playlist: out.join('\n'), files: files);
}

/// Where downloads live: the app's private support folder (tests point it at a temp folder).
final downloadsRootProvider = Provider<Future<Directory> Function()>(
  (ref) => Downloads._defaultRoot,
);

final downloadsProvider = ChangeNotifierProvider.autoDispose<Downloads>((ref) {
  final me = ref.watch(currentMeProvider);
  final rootOf = ref.watch(downloadsRootProvider);
  final scope = me == null
      ? 'signed-out'
      : '${me.tenant.id}-${Uri.encodeComponent(me.id)}';
  final downloads = Downloads(
    root: () async => Directory('${(await rootOf()).path}/$scope'),
  );
  unawaited(
    downloads
        .ready()
        .then((_) async {
          if (me != null) {
            await downloads.claim(scope);
            await downloads.sendQueuedReports(ref.read(downloadApiProvider));
            await downloads.recheck(ref.read(downloadApiProvider));
          }
        })
        .catchError((Object _) {}),
  );
  return downloads;
});
