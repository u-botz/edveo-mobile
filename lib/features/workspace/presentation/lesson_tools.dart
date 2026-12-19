import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../student/courses/data/course_detail_data.dart';
import '../../student/courses/presentation/lesson_video.dart';
import '../data/download_api.dart';
import '../data/downloads.dart';
import '../data/workspace_repository.dart';
import '../../auth/presentation/me_providers.dart';

class LessonTools extends ConsumerWidget {
  const LessonTools({super.key, required this.courseId, required this.lesson});
  final int courseId;
  final Lesson lesson;
  Future<void> _download(BuildContext context, WidgetRef ref) async {
    final store = ref.read(downloadsProvider);
    try {
      final tokenPath = lessonFilesPath(courseId, lesson.chapterId, lesson.id);
      final token = await ref.read(downloadApiProvider).get('$tokenPath/token');
      // The server's access decision is mandatory; never download just because a URL exists.
      if (jsonMap(token)['downloadable'] != true &&
          jsonMap(token)['can_download'] != true) {
        throw const FormatException(
          'Your educator has not enabled downloads for this lesson.',
        );
      }
      final qualities = await store.qualities(lesson.playbackUrl!);
      if (!context.mounted) return;
      final selected = await showModalBottomSheet<VideoQuality>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Download quality',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
              for (final quality in qualities)
                ListTile(
                  title: Text(quality.label),
                  onTap: () => Navigator.pop(c, quality),
                ),
            ],
          ),
        ),
      );
      if (selected == null) return;
      await store.download(
        api: ref.read(downloadApiProvider),
        courseId: courseId,
        chapterId: lesson.chapterId!,
        lessonId: lesson.id,
        title: lesson.title,
        chapterTitle: lesson.chapterTitle,
        quality: selected,
        resign: () async {
          ref.invalidate(
            lessonProvider((courseId: courseId, lessonId: lesson.id)),
          );
          return (await ref.read(
            lessonProvider((courseId: courseId, lessonId: lesson.id)).future,
          )).playbackUrl;
        },
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lesson saved for offline learning.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showWorkspaceError(
          context,
          e is DownloadError ? FormatException(e.message) : e,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(downloadsProvider);
    final progress = store.progress[downloadKey(courseId, lesson.id)];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          if (ref
                  .watch(currentMeProvider)
                  ?.hasModule('feature.student.notes') ==
              true)
            OutlinedButton.icon(
              onPressed: () => pushWorkspace(
                context,
                _LessonNote(courseId: courseId, lessonId: lesson.id),
              ),
              icon: const Icon(Icons.edit_note),
              label: const Text('My notes'),
            ),
          if (Downloads.supported &&
              lesson.kind == VideoKind.hls &&
              lesson.playbackUrl != null &&
              lesson.chapterId != null)
            OutlinedButton.icon(
              onPressed: progress == null
                  ? () => _download(context, ref)
                  : () => store.cancel(courseId, lesson.id),
              icon: Icon(
                progress == null ? Icons.download_outlined : Icons.close,
              ),
              label: Text(
                progress == null
                    ? 'Download'
                    : '${(progress * 100).round()}% · Cancel',
              ),
            ),
        ],
      ),
    );
  }
}

class _LessonNote extends ConsumerStatefulWidget {
  const _LessonNote({required this.courseId, required this.lessonId});
  final int courseId, lessonId;
  @override
  ConsumerState<_LessonNote> createState() => _LessonNoteState();
}

class _LessonNoteState extends ConsumerState<_LessonNote> {
  final _text = TextEditingController();
  bool _loading = true, _saving = false, _enabled = true, _hasNote = false;
  String? _error;
  String get _path =>
      '/api/mobile/student/courses/${widget.courseId}/lessons/${widget.lessonId}/note';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await ref.read(workspaceRepositoryProvider).data(_path);
      if (mounted) {
        setState(() {
          _text.text = jsonText(jsonMap(data['note'])['content']);
          _hasNote = data['note'] is Map;
          _enabled = data['enabled'] == true;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _enabled = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_text.text.trim().isEmpty) {
        if (_hasNote) {
          await ref.read(workspaceRepositoryProvider).dio.delete(_path);
        }
      } else {
        await ref
            .read(workspaceRepositoryProvider)
            .dio
            .put(_path, data: {'content': _text.text.trim()});
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('My lesson notes'),
      actions: [
        TextButton(
          onPressed: _loading || _saving || !_enabled ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                _enabled
                    ? 'Just for you. Capture ideas and things to practise.'
                    : 'Your educator has not enabled lesson notes.',
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _text,
                enabled: !_saving && _enabled,
                minLines: 12,
                maxLines: 30,
                maxLength: 5000,
                decoration: workspaceInput('Your notes'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
            ],
          ),
  );
}
