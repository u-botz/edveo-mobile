import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:edveo/features/courses/data/models/course_structure_model.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart' show apiMessage, studentDioProvider;
import 'course_manage_provider.dart';
import 'add_subject_bottom_sheet.dart';
import 'add_chapter_bottom_sheet.dart';
import 'add_video_lesson_bottom_sheet.dart';
import '../../../workspace/presentation/product_settings_screen.dart';
import '../../../workspace/presentation/upload_lesson_screen.dart';
import '../../../workspace/presentation/community_screen.dart';
import '../../../auth/presentation/me_providers.dart';

class CourseManageScreen extends ConsumerWidget {
  final int courseId;
  final String courseTitle;

  const CourseManageScreen({
    super.key,
    required this.courseId,
    required this.courseTitle,
  });

  void _addSubject(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SingleChildScrollView(child: AddSubjectBottomSheet(courseId: courseId)),
    );
  }

  void _addChapter(BuildContext context, {int? subjectId}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SingleChildScrollView(child: AddChapterBottomSheet(courseId: courseId, subjectId: subjectId)),
    );
  }

  Future<void> _addVideoLesson(BuildContext context, int chapterId, {int? subjectId}) async {
    final kind = await showModalBottomSheet<String>(context: context, showDragHandle: true, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(leading: const Icon(Icons.upload_file_outlined), title: const Text('Upload video or PDF'), subtitle: const Text('Choose a file from your phone'), onTap: () => Navigator.pop(c, 'upload')),
      ListTile(leading: const Icon(Icons.link_rounded), title: const Text('Paste a video link'), subtitle: const Text('YouTube or Vimeo'), onTap: () => Navigator.pop(c, 'link')),
    ])));
    if (kind == null || !context.mounted) return;
    if (kind == 'upload') {
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => UploadLessonScreen(courseId: courseId, chapterId: chapterId)));
      if (saved == true && context.mounted) ProviderScope.containerOf(context).read(courseManageProvider(courseId).notifier).refresh();
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SingleChildScrollView(child: AddVideoLessonBottomSheet(
        courseId: courseId,
        chapterId: chapterId,
        subjectId: subjectId,
      )),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(courseManageProvider(courseId));

    return Scaffold(
      appBar: AppBar(
        title: Text(courseTitle, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        actions: [
          if (ref.watch(currentMeProvider)?.hasModule('module.forum') == true)
            IconButton(tooltip: 'Course discussions', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseCommunityScreen(courseId: courseId, title: courseTitle))), icon: const Icon(Icons.forum_outlined)),
          IconButton(tooltip: 'Course settings and publishing', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductSettingsScreen(courseId: courseId))), icon: const Icon(Icons.tune_rounded)),
        ],
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        surfaceTintColor: Colors.white,
      ),
      backgroundColor: const Color(0xFFF9FAFB),
      body: switch (state) {
        CourseStructureLoading() => const Center(child: CircularProgressIndicator()),
        CourseStructureError(:final message) => _ErrorView(
            message: message,
            onRetry: () => ref.read(courseManageProvider(courseId).notifier).refresh(),
          ),
        CourseStructureLoaded(:final structure) => RefreshIndicator(
            onRefresh: () => ref.read(courseManageProvider(courseId).notifier).refresh(),
            child: _StructureView(
              structure: structure,
              onAddSubject: () => _addSubject(context),
              onAddChapter: ({int? subjectId}) => _addChapter(context, subjectId: subjectId),
              onAddVideoLesson: (chapterId, {int? subjectId}) =>
                  _addVideoLesson(context, chapterId, subjectId: subjectId),
            ),
          ),
      },
    );
  }
}

// ─── Structure view ───────────────────────────────────────────────────────────

class _StructureView extends StatelessWidget {
  final CourseStructureModel structure;
  final VoidCallback onAddSubject;
  final void Function({int? subjectId}) onAddChapter;
  final void Function(int chapterId, {int? subjectId}) onAddVideoLesson;

  const _StructureView({
    required this.structure,
    required this.onAddSubject,
    required this.onAddChapter,
    required this.onAddVideoLesson,
  });

  @override
  Widget build(BuildContext context) {
    if (structure.isSubjectMode) {
      return _SubjectModeView(
        structure: structure,
        onAddSubject: onAddSubject,
        onAddChapter: onAddChapter,
        onAddVideoLesson: onAddVideoLesson,
      );
    }
    return _ChapterModeView(
      structure: structure,
      onAddChapter: onAddChapter,
      onAddVideoLesson: onAddVideoLesson,
    );
  }
}

// ─── subject_chapter_lesson mode ─────────────────────────────────────────────

class _SubjectModeView extends StatelessWidget {
  final CourseStructureModel structure;
  final VoidCallback onAddSubject;
  final void Function({int? subjectId}) onAddChapter;
  final void Function(int chapterId, {int? subjectId}) onAddVideoLesson;

  const _SubjectModeView({
    required this.structure,
    required this.onAddSubject,
    required this.onAddChapter,
    required this.onAddVideoLesson,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      children: [
        ...structure.subjects.indexed.map((entry) {
              final (i, s) = entry;
              return _SubjectTile(
                courseId: structure.id,
                subject: s,
                initiallyExpanded: i == 0,
                onAddChapter: () => onAddChapter(subjectId: s.id),
                onAddVideoLesson: (chapterId) =>
                    onAddVideoLesson(chapterId, subjectId: s.id),
              );
            }),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onAddSubject,
          icon: const Icon(Icons.add),
          label: const Text('Add Subject'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _SubjectTile extends StatelessWidget {
  final int courseId;
  final SubjectStructure subject;
  final bool initiallyExpanded;
  final VoidCallback onAddChapter;
  final void Function(int chapterId) onAddVideoLesson;

  const _SubjectTile({
    required this.courseId,
    required this.subject,
    this.initiallyExpanded = false,
    required this.onAddChapter,
    required this.onAddVideoLesson,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        initiallyExpanded: initiallyExpanded,
        title: Text(subject.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        children: [
          ...subject.chapters.indexed.map((entry) {
                final (i, c) = entry;
                return _ChapterTile(
                  courseId: courseId,
                  chapter: c,
                  initiallyExpanded: i == 0,
                  onAddLesson: () => onAddVideoLesson(c.id),
                );
              }),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: OutlinedButton.icon(
              onPressed: onAddChapter,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Chapter'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(38),
                textStyle: const TextStyle(fontSize: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── chapter_lesson mode ──────────────────────────────────────────────────────

class _ChapterModeView extends StatelessWidget {
  final CourseStructureModel structure;
  final void Function({int? subjectId}) onAddChapter;
  final void Function(int chapterId, {int? subjectId}) onAddVideoLesson;

  const _ChapterModeView({
    required this.structure,
    required this.onAddChapter,
    required this.onAddVideoLesson,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      children: [
        ...structure.chapters.indexed.map((entry) {
              final (i, c) = entry;
              return _ChapterTile(
                courseId: structure.id,
                chapter: c,
                initiallyExpanded: i == 0,
                onAddLesson: () => onAddVideoLesson(c.id),
              );
            }),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => onAddChapter(),
          icon: const Icon(Icons.add),
          label: const Text('Add Chapter'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ─── Rename, delete, reorder (the website's course routes) ────────────────────

class _StructureEdits {
  _StructureEdits(this.context, this.ref, this.courseId);
  final BuildContext context;
  final WidgetRef ref;
  final int courseId;

  String get _chapters => '/api/tenant/courses/$courseId/chapters';

  Future<void> _run(Future<void> Function(Dio dio) call, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call(ref.read(studentDioProvider));
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiMessage(e))));
    }
    await ref.read(courseManageProvider(courseId).notifier).refresh();
  }

  Future<String?> _askTitle(String heading, String current) async {
    final text = TextEditingController(text: current);
    final title = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(heading),
        content: TextField(controller: text, autofocus: true, maxLength: 255),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, text.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    text.dispose();
    if (title == null || title == current) return null;
    if (title.length < 3) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Use at least 3 characters.')));
      }
      return null;
    }
    return title;
  }

  Future<bool> _confirm(String heading, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(heading),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> renameChapter(ChapterStructure c) async {
    final title = await _askTitle('Rename chapter', c.title);
    if (title != null) await _run((dio) => dio.put<Object?>('$_chapters/${c.id}', data: {'title': title}), 'Chapter renamed.');
  }

  Future<void> deleteChapter(ChapterStructure c) async {
    if (!await _confirm('Delete "${c.title}"?',
        'Its ${c.lessons.length} lesson(s) go with it. Students lose access. This cannot be undone.')) {
      return;
    }
    await _run((dio) => dio.delete<Object?>('$_chapters/${c.id}'), 'Chapter deleted.');
  }

  Future<void> lessonMenu(ChapterStructure c, int index) async {
    final l = c.lessons[index];
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(l.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'), onTap: () => Navigator.pop(s, 'rename')),
          if (index > 0)
            ListTile(leading: const Icon(Icons.arrow_upward_rounded), title: const Text('Move up'), onTap: () => Navigator.pop(s, 'up')),
          if (index < c.lessons.length - 1)
            ListTile(leading: const Icon(Icons.arrow_downward_rounded), title: const Text('Move down'), onTap: () => Navigator.pop(s, 'down')),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
            title: const Text('Delete', style: TextStyle(color: Color(0xFFDC2626))),
            onTap: () => Navigator.pop(s, 'delete'),
          ),
        ]),
      ),
    );
    final files = '$_chapters/${c.id}/files/${l.id}';
    switch (picked) {
      case 'rename':
        final title = await _askTitle('Rename lesson', l.title);
        if (title != null) await _run((dio) => dio.put<Object?>(files, data: {'title': title}), 'Lesson renamed.');
      case 'up' || 'down':
        final order = [...c.lessons];
        final to = picked == 'up' ? index - 1 : index + 1;
        order.insert(to, order.removeAt(index));
        await _run(
          (dio) => dio.post<Object?>('$_chapters/${c.id}/content/reorder', data: {'items': lessonOrder(c.lessons, order)}),
          'Order saved.',
        );
      case 'delete':
        if (await _confirm('Delete "${l.title}"?', 'Students lose this lesson and its progress. This cannot be undone.')) {
          await _run((dio) => dio.delete<Object?>(files), 'Lesson deleted.');
        }
    }
  }
}

/// The reorder body: the lessons' own sort numbers handed out in the new order, so tests and
/// text lessons sharing the chapter keep their places. Equal numbers fall back to 0, 1, 2…
List<Map<String, Object>> lessonOrder(List<LessonStructure> before, List<LessonStructure> after) {
  var slots = before.map((l) => l.sortOrder).toList()..sort();
  if (slots.toSet().length != slots.length) slots = [for (var i = 0; i < before.length; i++) i];
  return [
    // `video` names the course_files table on the server, whatever the file type.
    for (final (i, l) in after.indexed) {'id': l.id, 'type': 'video', 'sort_order': slots[i]},
  ];
}

// ─── Shared chapter tile ──────────────────────────────────────────────────────

class _ChapterTile extends ConsumerWidget {
  final int courseId;
  final ChapterStructure chapter;
  final bool initiallyExpanded;
  final VoidCallback onAddLesson;

  const _ChapterTile({
    required this.courseId,
    required this.chapter,
    this.initiallyExpanded = false,
    required this.onAddLesson,
  });

  static IconData _icon(LessonStructure l) => switch (l.fileType) {
        'simulation' => Icons.science_outlined,
        'pdf' || 'document' => Icons.description_outlined,
        'image' => Icons.image_outlined,
        _ => l.sourceType == 'youtube' ? Icons.smart_display_outlined : Icons.play_circle_outline,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edit = _StructureEdits(context, ref, courseId);
    final lessons = chapter.lessons;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.only(left: 12, right: 4),
        initiallyExpanded: initiallyExpanded,
        title: Text(chapter.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          PopupMenuButton<String>(
            tooltip: 'Chapter options',
            icon: const Icon(Icons.more_vert_rounded, size: 20),
            onSelected: (v) => v == 'rename' ? edit.renameChapter(chapter) : edit.deleteChapter(chapter),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename chapter')),
              PopupMenuItem(value: 'delete', child: Text('Delete chapter')),
            ],
          ),
          const Icon(Icons.expand_more_rounded),
        ]),
        children: [
          for (final (i, l) in lessons.indexed)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 24, right: 8),
              leading: Icon(_icon(l), color: const Color(0xFF6154D9), size: 20),
              title: Text(l.title, style: const TextStyle(fontSize: 13)),
              trailing: const Icon(Icons.more_horiz_rounded, size: 20),
              dense: true,
              onTap: () => edit.lessonMenu(chapter, i),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 24, 8),
            child: OutlinedButton.icon(
              onPressed: onAddLesson,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Lesson'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(34),
                textStyle: const TextStyle(fontSize: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Error view ───────────────────────────────────────────────────────────────

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.red),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 20),
            ElevatedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
