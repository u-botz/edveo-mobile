import '../../../workspace/presentation/lesson_tools.dart';
import '../../../workspace/data/workspace_repository.dart';
import '../../../../core/links.dart';
import '../../../../core/screen_guard.dart';
import '../../../../core/widgets/workspace_widgets.dart';
import 'dart:async';

import 'package:edveo/features/courses/data/providers/student_courses_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/courses/presentation/lesson_simulation.dart';
import 'package:edveo/features/student/courses/presentation/lesson_video.dart';
import 'package:edveo/features/student_home/data/providers/student_home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

const _accent = Color(0xFF6154D9);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);

/// One lesson: the video, Mark as done, its description and Up next.
/// Ported from edufill-app's lesson_screen.dart, without offline downloads and notes.
class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({super.key, required this.courseId, required this.lessonId});

  final int courseId;
  final int lessonId;

  @override
  ConsumerState<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends ConsumerState<LessonScreen> {
  bool? _completed;
  bool _saving = false;

  LessonKey get _key => (courseId: widget.courseId, lessonId: widget.lessonId);

  Future<void> _toggle(Lesson lesson) async {
    setState(() => _saving = true);
    try {
      final now = await toggleLessonComplete(ref.read(studentDioProvider), widget.courseId, lesson.id);
      if (!mounted) return;
      setState(() => _completed = now);
      // Progress shows on the course page, the Courses tab and Home's Continue Learning.
      ref.invalidate(courseDetailProvider(widget.courseId));
      ref.invalidate(studentAllCoursesProvider);
      ref.invalidate(studentHomeProvider);
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiMessage(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The video played to its end: mark the lesson done (as simulations do) and offer the next one.
  void _ended(Lesson lesson) {
    if (!mounted) return;
    if (!_saving && !(_completed ?? lesson.isCompleted)) _toggle(lesson);
    final next = lesson.nextLessonId;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Lesson marked as done.'),
      duration: const Duration(seconds: 8),
      action: next == null
          ? null
          : SnackBarAction(
              label: 'Next lesson',
              onPressed: () {
                if (mounted) context.pushReplacement('/student/courses/${widget.courseId}/lessons/$next');
              },
            ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(lessonProvider(_key));
    return ScreenGuard(child: Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Lesson'),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _accent)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(lessonProvider(_key)),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (lesson) {
          final completed = _completed ?? lesson.isCompleted;
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              if (lesson.kind == VideoKind.simulation)
                LessonSimulation(
                  url: lesson.playbackUrl,
                  title: lesson.title,
                  // The completion call toggles, so it only runs while the lesson is still not done.
                  onOpenedLongEnough: () {
                    if (mounted && !_saving && !(_completed ?? lesson.isCompleted)) _toggle(lesson);
                  },
                )
              else if (lesson.fileType == 'video')
                _Player(lesson: lesson, courseId: widget.courseId, onEnded: () => _ended(lesson))
              else Padding(padding: const EdgeInsets.all(20), child: FilledButton.icon(onPressed: () async {
                try {
                  final resource = await ref.read(workspaceRepositoryProvider).data('/api/tenant/courses/${widget.courseId}/files/${lesson.id}/resource-url');
                  if (context.mounted) await openExternal(context, jsonText(resource['view_url']));
                } catch (e) { if (context.mounted) showWorkspaceError(context, e); }
              }, icon: const Icon(Icons.description_outlined), label: const Text('Open lesson resource'))),
              LessonTools(courseId: widget.courseId, lesson: lesson),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (lesson.chapterTitle != null)
                      Text(
                        lesson.chapterTitle!.toUpperCase(),
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800, color: _accent, letterSpacing: 0.6),
                      ),
                    const SizedBox(height: 6),
                    Text(lesson.title,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
                    if (lesson.teacherName != null) ...[
                      const SizedBox(height: 4),
                      Text(lesson.teacherName!, style: const TextStyle(fontSize: 13, color: _muted)),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: completed
                          ? OutlinedButton.icon(
                              onPressed: _saving ? null : () => _toggle(lesson),
                              icon: const Icon(Icons.check_circle_rounded, color: _accent),
                              label: const Text('Done'),
                            )
                          : FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: _accent),
                              onPressed: _saving ? null : () => _toggle(lesson),
                              icon: const Icon(Icons.check_rounded),
                              label: const Text('Mark as done'),
                            ),
                    ),
                    if (lesson.description != null && _plain(lesson.description!).isNotEmpty) ...[
                      const SizedBox(height: 22),
                      const Text('About this lesson',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
                      const SizedBox(height: 6),
                      Text(_plain(lesson.description!),
                          style: const TextStyle(fontSize: 14, color: _ink, height: 1.45)),
                    ],
                    if (lesson.nextLessonId != null) ...[
                      const SizedBox(height: 26),
                      Material(
                        color: const Color(0xFFF7F7FA),
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Color(0xFFE5E7EB)),
                          ),
                          leading: const Icon(Icons.skip_next_rounded, color: _accent),
                          title: const Text('UP NEXT',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _muted)),
                          subtitle: Text(lesson.nextLessonTitle ?? 'Next lesson',
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.pushReplacement(
                              '/student/courses/${widget.courseId}/lessons/${lesson.nextLessonId}'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ));
  }

  /// Lesson descriptions are written in the web editor and may carry HTML.
  static String _plain(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .trim();
}

class _Player extends StatelessWidget {
  const _Player({required this.lesson, required this.courseId, required this.onEnded});

  final Lesson lesson;
  final int courseId;
  final VoidCallback onEnded;

  @override
  Widget build(BuildContext context) {
    final url = lesson.playbackUrl;
    return switch (lesson.kind) {
      VideoKind.hls => LessonVideo(
          url: url!,
          courseId: courseId,
          lessonId: lesson.id,
          chapterId: lesson.chapterId,
          onEnded: onEnded,
        ),
      VideoKind.youtube => _YouTubePlayer(
          source: url!,
          filesPath: lessonFilesPath(courseId, lesson.chapterId, lesson.id),
          onEnded: onEnded,
        ),
      VideoKind.vimeo => _Placeholder(
          message: 'This lesson plays on Vimeo.',
          action: 'Watch on Vimeo',
          onAction: () => openExternal(context, url!),
        ),
      // Shown by LessonSimulation above, never through this player.
      VideoKind.simulation || VideoKind.none => const _Placeholder(message: 'This lesson has no video.'),
    };
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.message, this.action, this.onAction});

  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 180),
      color: const Color(0xFF14532D),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: const TextStyle(color: Colors.white, fontSize: 13), textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: onAction,
              child: Text(action!),
            ),
          ],
        ],
      ),
    );
  }
}

class _YouTubePlayer extends ConsumerStatefulWidget {
  const _YouTubePlayer({required this.source, required this.filesPath, required this.onEnded});

  final VoidCallback onEnded;

  /// A YouTube video id or URL.
  final String source;

  /// The lesson's file routes, for watch reporting (see lessonFilesPath).
  final String filesPath;

  @override
  ConsumerState<_YouTubePlayer> createState() => _YouTubePlayerState();
}

class _YouTubePlayerState extends ConsumerState<_YouTubePlayer> with WidgetsBindingObserver {
  late final YoutubePlayerController _controller = YoutubePlayerController(
    initialVideoId: YoutubePlayer.convertUrlToId(widget.source) ?? widget.source,
    flags: const YoutubePlayerFlags(autoPlay: true, enableCaption: false),
  )..addListener(_onTick);

  // The same watch reporting as the native player, so YouTube lessons count too.
  late final _watch = WatchReporter(ref.read(studentDioProvider), widget.filesPath);

  String? _watermark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  // Send what was watched before the app is backgrounded: the OS may kill it there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) unawaited(_watch.report());
  }

  Future<void> _start() async {
    final data = await _watch.start();
    if (!mounted) return;
    setState(() => _watermark =
        data == null ? fallbackWatermark(ref) : J.strOrNull(J.map(data['watermark'])['text']));
  }

  void _onTick() {
    final v = _controller.value;
    if (screenCaptured.value && v.isPlaying) _controller.pause();
    _watch.tracker.update(v.position, _controller.metadata.duration, playing: v.isPlaying);
    final ended = v.playerState == PlayerState.ended;
    if (ended && !_ended) widget.onEnded();
    _ended = ended;
  }

  bool _ended = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watch.dispose();
    _controller
      ..removeListener(_onTick)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      YoutubePlayer(
        controller: _controller,
        showVideoProgressIndicator: true,
        progressIndicatorColor: _accent,
        progressColors: const ProgressBarColors(playedColor: _accent, handleColor: _accent),
      ),
      if (_watermark != null) Positioned.fill(child: VideoWatermark(text: _watermark!)),
    ]);
  }
}
