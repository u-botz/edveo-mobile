import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:go_router/go_router.dart';
import '../../../core/storage/token_storage.dart';
import '../../auth/presentation/me_providers.dart';
import '../../student/exams/data/exam_backup.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../../core/screen_guard.dart';
import '../../student/courses/presentation/lesson_video.dart' show VideoWatermark, WatchTracker, playbackSpeeds;
import '../data/downloads.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key, this.offline = false});
  final bool offline;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(downloadsProvider);
    final lessons = store.lessons;
    return Scaffold(
      appBar: AppBar(
        title: Text(offline ? 'Offline downloads' : 'Downloads'),
        actions: [
          if (offline)
            TextButton(
              onPressed: () => context.go('/role-router'),
              child: const Text('Reconnect'),
            ),
          if (offline)
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await TokenStorage.clearSession();
                await ref.read(examBackupProvider).clearAll();
                ref.read(currentMeProvider.notifier).state = null;
                if (context.mounted) context.go('/');
              },
            ),
        ],
      ),
      body: !Downloads.supported
          ? const WorkspaceEmpty(
              title: 'Downloads on Android',
              message:
                  'Supported video lessons can be saved on an Android device. You can stream lessons on this device.',
            )
          : lessons.isEmpty
          ? const WorkspaceEmpty(
              icon: Icons.download_for_offline_outlined,
              title: 'Take your learning with you',
              message:
                  'Open a supported video lesson and choose Download. Downloads stay available for 7 days between access checks.',
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final lesson in lessons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: WorkspaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        leading: Icon(
                          store.canPlay(lesson)
                              ? Icons.play_circle_outline
                              : Icons.lock_clock_outlined,
                        ),
                        title: Text(
                          lesson.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${lesson.quality} · ${(lesson.bytes / 1048576).toStringAsFixed(1)} MB\n${store.canPlay(lesson) ? 'Ready to watch offline' : 'Connect online to renew access'}',
                        ),
                        isThreeLine: true,
                        onTap: store.canPlay(lesson)
                            ? () => pushWorkspace(
                                context,
                                OfflineLessonScreen(record: lesson),
                              )
                            : null,
                        trailing: IconButton(
                          tooltip: 'Remove download',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            final remove = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('Remove this download?'),
                                content: const Text(
                                  'You can download it again while you have access to the course.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('Keep'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (remove == true) {
                              await store.remove(
                                lesson.courseId,
                                lesson.lessonId,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class OfflineLessonScreen extends ConsumerStatefulWidget {
  const OfflineLessonScreen({super.key, required this.record});
  final DownloadRecord record;
  @override
  ConsumerState<OfflineLessonScreen> createState() =>
      _OfflineLessonScreenState();
}

class _OfflineLessonScreenState extends ConsumerState<OfflineLessonScreen> {
  VideoPlayerController? _video;
  Object? _error;
  late final Downloads _downloads;
  final _watch = WatchTracker();
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _downloads = ref.read(downloadsProvider);
    _open();
  }

  Future<void> _open() async {
    final path = _downloads.playablePath(
      widget.record.courseId,
      widget.record.lessonId,
    );
    if (path == null) {
      setState(
        () => _error = const FormatException(
          'Connect online to renew access to this lesson.',
        ),
      );
      return;
    }
    final video = VideoPlayerController.file(File(path));
    try {
      await video.initialize();
      if (!mounted) {
        await video.dispose();
        return;
      }
      video.addListener(_update);
      setState(() => _video = video);
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => _report());
    } catch (e) {
      await video.dispose();
      if (mounted) setState(() => _error = e);
    }
  }

  void _update() {
    final video = _video;
    if (video == null) return;
    if (screenCaptured.value && video.value.isPlaying) video.pause();
    _watch.update(
      video.value.position,
      video.value.duration,
      playing: video.value.isPlaying,
    );
    if (mounted) setState(() {});
  }

  void _report() {
    final body = _watch.take('');
    if (body != null) _downloads.queueReport(widget.record.filesPath, body);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _report();
    _video?.removeListener(_update);
    unawaited(_video?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      downloadsProvider,
    ); // Keep the scoped store alive during playback.
    final video = _video;
    return ScreenGuard(child: Scaffold(
      appBar: AppBar(title: Text(widget.record.title)),
      body: _error != null
          ? WorkspaceEmpty(
              title: 'Could not play download',
              message: friendlyError(_error!),
            )
          : video == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AspectRatio(
                  aspectRatio: video.value.aspectRatio > 0
                      ? video.value.aspectRatio
                      : 16 / 9,
                  child: Stack(
                    children: [
                      Positioned.fill(child: VideoPlayer(video)),
                      if (widget.record.watermark != null)
                        Positioned.fill(
                          child: VideoWatermark(text: widget.record.watermark!),
                        ),
                    ],
                  ),
                ),
                VideoProgressIndicator(
                  video,
                  allowScrubbing: true,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  children: [
                    IconButton(
                      tooltip: 'Back 10 seconds',
                      onPressed: () => video.seekTo(
                        Duration(
                          milliseconds:
                              (video.value.position.inMilliseconds - 10000)
                                  .clamp(
                                    0,
                                    video.value.duration.inMilliseconds,
                                  ),
                        ),
                      ),
                      icon: const Icon(Icons.replay_10),
                    ),
                    IconButton(
                      tooltip: video.value.isPlaying ? 'Pause' : 'Play',
                      onPressed: () =>
                          video.value.isPlaying ? video.pause() : video.play(),
                      icon: Icon(
                        video.value.isPlaying
                            ? Icons.pause_circle
                            : Icons.play_circle,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Forward 10 seconds',
                      onPressed: () => video.seekTo(
                        Duration(
                          milliseconds:
                              (video.value.position.inMilliseconds + 10000)
                                  .clamp(
                                    0,
                                    video.value.duration.inMilliseconds,
                                  ),
                        ),
                      ),
                      icon: const Icon(Icons.forward_10),
                    ),
                    PopupMenuButton<double>(
                      tooltip: 'Playback speed',
                      initialValue: video.value.playbackSpeed,
                      onSelected: video.setPlaybackSpeed,
                      itemBuilder: (_) => [
                        for (final s in playbackSpeeds)
                          PopupMenuItem(value: s, child: Text('$s×')),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text('${video.value.playbackSpeed}×'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'Watching offline. Your watch progress will sync when you reconnect.',
                ),
              ],
            ),
    ));
  }
}
