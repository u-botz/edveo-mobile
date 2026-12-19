import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:edveo/core/links.dart';
import 'package:edveo/core/screen_guard.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

// Ported from edufill-app/lib/features/courses/lesson_video.dart, without picture-in-picture and
// offline downloads (both need native Android code this app does not have yet).

const _accent = Color(0xFF6154D9);

/// Same steps as the website's player.
const playbackSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

/// One rendition from an HLS master playlist.
class VideoQuality {
  const VideoQuality(this.label, this.url, this.height);
  final String label;
  final String url;
  final int height;
}

/// The renditions in an HLS master playlist, best first. Empty for a media playlist or an MP4.
List<VideoQuality> parseHlsVariants(String playlist, Uri base) {
  final lines = playlist.split('\n').map((l) => l.trim()).toList();
  final byLabel = <String, VideoQuality>{};
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    final uri = lines.skip(i + 1).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
    if (uri.isEmpty) continue;
    final height = int.tryParse(RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(lines[i])?.group(1) ?? '');
    final bandwidth = int.tryParse(RegExp(r'BANDWIDTH=(\d+)').firstMatch(lines[i])?.group(1) ?? '');
    final label = height != null ? '${height}p' : (bandwidth != null ? '${bandwidth ~/ 1000} kbps' : uri);
    byLabel[label] = VideoQuality(label, base.resolve(uri).toString(), height ?? (bandwidth ?? 0) ~/ 1000);
  }
  return byLabel.values.toList()..sort((a, b) => b.height.compareTo(a.height));
}

/// Watched-interval reporting for `POST …/files/{id}/heartbeat`, the website's `useVideoHeartbeat`:
/// each report is the stretch actually played since the last one, so a seek is not "watched".
class WatchTracker {
  int _last = 0;
  int _lastSent = -1;
  int _segmentStart = 0;
  bool _playing = false;
  int? duration;

  /// Stretches a pause or seek closed since the last report: they go out with the next one.
  final List<List<int>> _closed = [];

  void update(Duration position, Duration total, {required bool playing}) {
    final pos = position.inSeconds;
    if (total > Duration.zero) duration = total.inSeconds;
    // A play after a pause, or a jump the player didn't play through, starts a new interval.
    if ((playing && !_playing) || (pos - _last).abs() > 5) {
      if (_last > _segmentStart) _closed.add([_segmentStart, _last]);
      _segmentStart = pos;
    }
    _last = pos;
    _playing = playing;
  }

  /// The next report, or null when nothing new was watched.
  Map<String, Object>? take(String token) {
    if (_last == _lastSent && _closed.isEmpty) return null;
    final closed = _closed.take(20).toList(); // the server takes 20; the rest wait for the next report
    _closed.removeRange(0, closed.length);
    final body = <String, Object>{
      'position_seconds': _last,
      'segment_start': min(_segmentStart, _last),
      'token': token,
      if (duration != null && duration! > 0) 'duration_seconds': duration!,
      if (closed.isNotEmpty) 'segments': closed,
    };
    _segmentStart = _last;
    _lastSent = _last;
    return body;
  }

  /// Puts back a report [take] gave that could not be sent, so the next report carries it.
  void giveBack(Map<String, Object> body) {
    final start = body['segment_start']! as int;
    final end = body['position_seconds']! as int;
    _closed.insertAll(0, [...?body['segments'] as List<List<int>>?, if (end > start) [start, end]]);
    _lastSent = -1;
  }
}

/// The lesson's file routes (token, heartbeat); empty when it sits in no chapter.
String lessonFilesPath(int courseId, int? chapterId, int lessonId) =>
    chapterId == null ? '' : '/api/tenant/courses/$courseId/chapters/$chapterId/files/$lessonId';

/// Sends what a student watches of one lesson to `POST …/heartbeat` every 30 s and when they
/// leave, for any player (R2 here, YouTube in lesson_screen.dart). Teachers see this as
/// watch time on the website.
class WatchReporter {
  WatchReporter(this._dio, this._base);

  final Dio _dio;
  final String _base;
  final tracker = WatchTracker();
  String? _token;
  Timer? _timer;

  /// Fetches the watch token and starts reporting. Returns the token response (watermark,
  /// captions), or null when it couldn't be had — playback works without it.
  Future<Map<String, dynamic>?> start() async {
    if (_base.isEmpty) return null;
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(report()));
    return _fetchToken();
  }

  Future<Map<String, dynamic>?> _fetchToken() async {
    try {
      final data = J.map(J.map((await _dio.get<Object?>('$_base/token')).data)['data']);
      _token = J.strOrNull(data['token']);
      return data;
    } on DioException catch (e) {
      if (kDebugMode) debugPrint('WATCH TOKEN FAILED: ${e.response?.statusCode} $e');
      return null;
    }
  }

  Future<void> report() async {
    if (_base.isEmpty) return;
    // The first token call may have failed on a bad connection: try again rather than lose the session.
    if (_token == null) await _fetchToken();
    final token = _token;
    if (token == null) return;
    final body = tracker.take(token);
    if (body == null) return;
    try {
      await _dio.post<Object?>('$_base/heartbeat', data: body);
    } on DioException catch (e) {
      // The watch token lasts an hour: a long lecture or a long pause outlives it. The server
      // answers 403; fetch a fresh one and send this report again, once.
      if (e.response?.statusCode != 403) return tracker.giveBack(body);
      _token = null;
      try {
        await _fetchToken();
        final fresh = _token;
        if (fresh == null) return tracker.giveBack(body);
        await _dio.post<Object?>('$_base/heartbeat', data: {...body, 'token': fresh});
      } on DioException {
        tracker.giveBack(body);
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    unawaited(report());
  }
}

/// The watermark when the token call failed: the student's own name, so blocking that call
/// doesn't give a clean copy of the video.
String? fallbackWatermark(WidgetRef ref) {
  final me = ref.read(currentMeProvider);
  return me == null ? null : [me.displayName, me.email].where((s) => s.trim().isNotEmpty).join(' · ');
}

/// The native player for R2 video lessons, with the website player's controls.
class LessonVideo extends ConsumerStatefulWidget {
  const LessonVideo({
    super.key,
    required this.url,
    required this.courseId,
    required this.lessonId,
    this.chapterId,
    this.onEnded,
  });

  final String url;
  final int courseId;
  final int lessonId;
  final int? chapterId;

  /// Called once each time the video plays to its end.
  final VoidCallback? onEnded;

  @override
  ConsumerState<LessonVideo> createState() => _LessonVideoState();
}

class _LessonVideoState extends ConsumerState<LessonVideo> with WidgetsBindingObserver {
  // Never the API's Dio: that one would send the student's bearer token to the video storage.
  final _media = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)))
    ..interceptors.add(mediaHeadersInterceptor);

  /// Swapped when the student picks another quality; the surface listens to this.
  final controller = ValueNotifier<VideoPlayerController?>(null);
  bool failed = false;

  List<VideoQuality> qualities = const [];
  VideoQuality? quality; // null = Auto (the master playlist)
  List<Map<String, dynamic>> captions = const [];
  String? captionLang;
  String? watermark;

  late final _watch = WatchReporter(
    ref.read(studentDioProvider),
    lessonFilesPath(widget.courseId, widget.chapterId, widget.lessonId),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open(widget.url, play: true));
    unawaited(_loadExtras());
    unawaited(_loadQualities());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watch.dispose();
    final c = controller.value;
    c?.removeListener(_onTick);
    c?.dispose();
    controller.dispose();
    _media.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) unawaited(_watch.report());
  }

  /// Opens [url], replacing the current player. Returns false when it couldn't be loaded.
  /// Callers never run two at once (see [setQuality]).
  Future<bool> _open(String url, {required bool play}) async {
    final old = controller.value;
    final next = VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: await mediaHeaders());
    try {
      await next.initialize();
    } catch (e) {
      // Debug builds only: the URL carries a signed token.
      if (kDebugMode) debugPrint('LESSON VIDEO FAILED: $e\nURL: $url');
      await next.dispose();
      if (!mounted) return false;
      if (old == null) {
        setState(() => failed = true);
      } else {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text("That quality couldn't be loaded.")));
      }
      return false;
    }
    if (!mounted) {
      await next.dispose();
      return false;
    }
    if (old != null) {
      // Stop the old stream first, then carry on from where it actually stopped: it kept
      // playing while the new one loaded. Its ticks no longer reach the watch tracker.
      old.removeListener(_onTick);
      await old.pause();
      await next.setPlaybackSpeed(old.value.playbackSpeed);
      await next.setVolume(old.value.volume);
      await next.seekTo(old.value.position);
    }
    await _applyCaptions(next);
    if (!mounted) {
      await next.dispose();
      return false;
    }
    next.addListener(_onTick);
    controller.value = next;
    if (play) await next.play();
    if (old != null) await old.dispose();
    if (mounted) setState(() {});
    return true;
  }

  void _onTick() {
    final v = controller.value?.value;
    if (v == null) return;
    if (screenCaptured.value && v.isPlaying) controller.value?.pause();
    _watch.tracker.update(v.position, v.duration, playing: v.isPlaying);
    if (v.isCompleted && !_ended) widget.onEnded?.call();
    _ended = v.isCompleted;
  }

  bool _ended = false;

  /// Watermark, captions and the watch token come from the website's token endpoint.
  Future<void> _loadExtras() async {
    final data = await _watch.start();
    if (!mounted) return;
    if (data == null) return setState(() => watermark = fallbackWatermark(ref));
    setState(() {
      watermark = J.strOrNull(J.map(data['watermark'])['text']);
      captions = J.list(data['captions']).where((c) => J.strOrNull(c['src']) != null).toList();
      captionLang =
          captions.where((c) => J.boolean(c['default'])).map((c) => J.strOrNull(c['srclang'])).firstOrNull;
    });
    final c = controller.value;
    if (c != null && captionLang != null) await _applyCaptions(c);
  }

  Future<void> _loadQualities() async {
    if (!widget.url.contains('.m3u8')) return;
    try {
      final r = await _media.get<String>(widget.url, options: Options(responseType: ResponseType.plain));
      final found = parseHlsVariants(r.data ?? '', Uri.parse(widget.url));
      if (mounted && found.length > 1) setState(() => qualities = found);
    } on DioException {
      // No picker; the player still adapts quality by itself.
    }
  }

  Future<void> _applyCaptions(VideoPlayerController c) async {
    final track = captions.where((t) => J.strOrNull(t['srclang']) == captionLang).firstOrNull;
    if (track == null) return c.setClosedCaptionFile(null);
    try {
      final r = await _media.get<String>(J.str(track['src']), options: Options(responseType: ResponseType.plain));
      await c.setClosedCaptionFile(Future.value(WebVTTCaptionFile(r.data ?? '')));
    } on DioException {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text("Captions couldn't be loaded.")));
      }
    }
  }

  bool _switching = false;

  Future<void> setQuality(VideoQuality? q) async {
    final c = controller.value;
    // One switch at a time: two would both replace the same player.
    if (c == null || _switching || q?.url == quality?.url) return;
    _switching = true;
    try {
      final ok = await _open(q?.url ?? widget.url, play: c.value.isPlaying);
      if (ok && mounted) setState(() => quality = q);
    } finally {
      _switching = false;
    }
  }

  Future<void> setCaption(String? lang) async {
    setState(() => captionLang = lang);
    final c = controller.value;
    if (c != null) await _applyCaptions(c);
  }

  Future<void> fullScreen() async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (route) => Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: _VideoSurface(player: this, fullScreen: true, onFullScreen: () => Navigator.of(route).pop()),
          ),
        ),
      ),
    );
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Color(0xFF111827),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                "This video couldn't be played. Check your connection and try again.",
                style: TextStyle(color: Colors.white, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }
    if (controller.value == null) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      );
    }
    return ColoredBox(color: Colors.black, child: _VideoSurface(player: this, onFullScreen: fullScreen));
  }
}

class _VideoSurface extends StatefulWidget {
  const _VideoSurface({required this.player, required this.onFullScreen, this.fullScreen = false});

  final _LessonVideoState player;
  final VoidCallback onFullScreen;
  final bool fullScreen;

  @override
  State<_VideoSurface> createState() => _VideoSurfaceState();
}

class _VideoSurfaceState extends State<_VideoSurface> {
  VideoPlayerController? _c;
  bool _controls = true;
  Timer? _hide;
  String? _flash; // "−10s" / "+10s" after a double tap
  Timer? _flashTimer;
  Offset? _tapAt;

  _LessonVideoState get p => widget.player;

  @override
  void initState() {
    super.initState();
    p.controller.addListener(_swap);
    _swap();
    _scheduleHide();
  }

  @override
  void dispose() {
    p.controller.removeListener(_swap);
    _c?.removeListener(_tick);
    _hide?.cancel();
    _flashTimer?.cancel();
    super.dispose();
  }

  void _swap() {
    _c?.removeListener(_tick);
    _c = p.controller.value;
    _c?.addListener(_tick);
    _tick();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  /// Controls fade out after 3 s of playing, like the website.
  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_c?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  void _show() {
    setState(() => _controls = true);
    _scheduleHide();
  }

  void _seekBy(int seconds) {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    final to = v.position + Duration(seconds: seconds);
    c.seekTo(to < Duration.zero ? Duration.zero : (to > v.duration ? v.duration : to));
    _scheduleHide();
  }

  void _doubleTap(double width) {
    final x = _tapAt?.dx ?? width / 2;
    if (x < width / 3) {
      _seekBy(-10);
      _flashText('−10s');
    } else if (x > width * 2 / 3) {
      _seekBy(10);
      _flashText('+10s');
    } else {
      _togglePlay();
    }
  }

  void _flashText(String text) {
    _flashTimer?.cancel();
    setState(() => _flash = text);
    _flashTimer = Timer(const Duration(milliseconds: 700), () => mounted ? setState(() => _flash = null) : null);
  }

  void _togglePlay() {
    final c = _c;
    if (c == null) return;
    c.value.isPlaying ? c.pause() : c.play();
    _show();
  }

  void _toggleMute() {
    final c = _c;
    if (c == null) return;
    c.setVolume(c.value.volume > 0 ? 0 : 1);
    _scheduleHide();
  }

  static String _t(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  static String _speedLabel(double s) => '${s.toString().replaceAll(RegExp(r'\.0$'), '')}×';

  Future<void> _settings() async {
    _hide?.cancel();
    final c = _c;
    if (c == null) return;
    final caption = p.captions.where((t) => J.strOrNull(t['srclang']) == p.captionLang).firstOrNull;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.speed_rounded),
              title: const Text('Playback speed'),
              trailing: Text(_speedLabel(c.value.playbackSpeed)),
              onTap: () => Navigator.pop(sheet, 'speed'),
            ),
            if (p.qualities.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.high_quality_rounded),
                title: const Text('Quality'),
                trailing: Text(p.quality?.label ?? 'Auto'),
                onTap: () => Navigator.pop(sheet, 'quality'),
              ),
            if (p.captions.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.closed_caption_rounded),
                title: const Text('Captions'),
                trailing: Text(caption == null ? 'Off' : J.str(caption['label'], J.str(caption['srclang']))),
                onTap: () => Navigator.pop(sheet, 'captions'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (picked) {
      case 'speed':
        final s = await _choose<double>(
            'Playback speed', [for (final s in playbackSpeeds) (s, _speedLabel(s))], c.value.playbackSpeed);
        if (s != null) await _c?.setPlaybackSpeed(s);
      case 'quality':
        final q = await _choose<VideoQuality?>(
            'Quality', [(null, 'Auto'), for (final q in p.qualities) (q, q.label)], p.quality);
        await p.setQuality(q);
      case 'captions':
        final l = await _choose<String?>('Captions', [
          (null, 'Off'),
          for (final t in p.captions) (J.strOrNull(t['srclang']), J.str(t['label'], J.str(t['srclang']))),
        ], p.captionLang);
        if (l != p.captionLang) await p.setCaption(l);
    }
    _scheduleHide();
  }

  /// A bottom-sheet radio list. Returns the current value when dismissed, so callers can compare.
  Future<T?> _choose<T>(String title, List<(T, String)> options, T current) async {
    final result = await showModalBottomSheet<(T,)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              for (final (value, label) in options)
                ListTile(
                  title: Text(label),
                  trailing: value == current ? const Icon(Icons.check_rounded, color: _accent) : null,
                  onTap: () => Navigator.pop(sheet, (value,)),
                ),
            ],
          ),
        ),
      ),
    );
    return result == null ? current : result.$1;
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return const SizedBox.shrink();
    final v = c.value;
    final showControls = _controls || !v.isPlaying;
    const white = Colors.white;
    return AspectRatio(
      aspectRatio: v.aspectRatio == 0 ? 16 / 9 : v.aspectRatio,
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _controls && v.isPlaying ? setState(() => _controls = false) : _show(),
          onDoubleTapDown: (d) => _tapAt = d.localPosition,
          onDoubleTap: () => _doubleTap(box.maxWidth),
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(c),
              if (v.caption.text.isNotEmpty)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: showControls ? 52 : 14,
                  child: ClosedCaption(text: v.caption.text, textStyle: const TextStyle(fontSize: 15, color: white)),
                ),
              if (p.watermark != null) VideoWatermark(text: p.watermark!),
              if (_flash != null)
                Align(
                  alignment: _flash!.startsWith('+') ? const Alignment(0.7, 0) : const Alignment(-0.7, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: Text(_flash!, style: const TextStyle(color: white, fontWeight: FontWeight.w800)),
                  ),
                ),
              if (v.isBuffering && v.isPlaying) const Center(child: CircularProgressIndicator(color: white)),
              IgnorePointer(
                ignoring: !showControls,
                child: AnimatedOpacity(
                  opacity: showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black38, Colors.transparent, Colors.black54],
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          right: 4,
                          child: IconButton(
                            color: white,
                            tooltip: 'Settings',
                            onPressed: _settings,
                            icon: const Icon(Icons.settings_rounded),
                          ),
                        ),
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                iconSize: 34,
                                color: white,
                                tooltip: 'Back 10 seconds',
                                onPressed: () => _seekBy(-10),
                                icon: const Icon(Icons.replay_10_rounded),
                              ),
                              const SizedBox(width: 18),
                              IconButton.filled(
                                iconSize: 40,
                                style: IconButton.styleFrom(backgroundColor: _accent),
                                tooltip: v.isPlaying ? 'Pause' : 'Play',
                                onPressed: _togglePlay,
                                icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: white),
                              ),
                              const SizedBox(width: 18),
                              IconButton(
                                iconSize: 34,
                                color: white,
                                tooltip: 'Forward 10 seconds',
                                onPressed: () => _seekBy(10),
                                icon: const Icon(Icons.forward_10_rounded),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 4,
                          right: 4,
                          bottom: 2,
                          child: Row(
                            children: [
                              IconButton(
                                color: white,
                                tooltip: v.volume > 0 ? 'Mute' : 'Unmute',
                                onPressed: _toggleMute,
                                icon: Icon(v.volume > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                              ),
                              Text(
                                '${_t(v.position)} / ${_t(v.duration)}',
                                style: const TextStyle(color: white, fontSize: 12),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: VideoProgressIndicator(
                                  c,
                                  allowScrubbing: true,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  colors: const VideoProgressColors(
                                    playedColor: _accent,
                                    bufferedColor: Colors.white38,
                                    backgroundColor: Colors.white24,
                                  ),
                                ),
                              ),
                              IconButton(
                                color: white,
                                tooltip: widget.fullScreen ? 'Exit full screen' : 'Full screen',
                                onPressed: widget.onFullScreen,
                                icon: Icon(
                                    widget.fullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The learner's own identity drifting over the video, like the website's VideoWatermarkOverlay:
/// a leaked recording can be traced back to whoever recorded it.
class VideoWatermark extends StatefulWidget {
  const VideoWatermark({super.key, required this.text});

  final String text;

  @override
  State<VideoWatermark> createState() => _VideoWatermarkState();
}

class _VideoWatermarkState extends State<VideoWatermark> {
  // Away from the centre and the bottom strip where the controls are.
  static const _spots = [
    Alignment(-0.85, -0.8),
    Alignment(-0.1, -0.8),
    Alignment(0.75, -0.8),
    Alignment(-0.8, -0.3),
    Alignment(0.7, -0.3),
    Alignment(-0.3, 0.05),
    Alignment(-0.75, 0.35),
    Alignment(0.6, 0.35),
    Alignment(0.05, -0.55),
  ];
  final _random = Random();
  late int _i = _random.nextInt(_spots.length);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) {
      setState(() => _i = (_i + 1 + _random.nextInt(_spots.length - 1)) % _spots.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedAlign(
        alignment: _spots[_i],
        duration: const Duration(milliseconds: 1200),
        curve: Curves.easeInOut,
        child: Text(
          widget.text,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0x8CFFFFFF),
            shadows: [Shadow(color: Color(0xD9000000), blurRadius: 3, offset: Offset(0, 1))],
          ),
        ),
      ),
    );
  }
}
