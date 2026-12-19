import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _accent = Color(0xFF6154D9);
const _accentWash = Color(0xFFF1EFFB);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _border = Color(0xFFE5E7EB);

/// A course's progress, Continue card and chapters. Ported from edufill-app's course_screen.dart.
class CourseDetailScreen extends ConsumerWidget {
  const CourseDetailScreen({super.key, required this.courseId});

  final int courseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = courseDetailProvider(courseId);
    final async = ref.watch(provider);
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(async.valueOrNull?.title ?? 'Course', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: _accent)),
        error: (e, _) => _ErrorState(message: apiMessage(e), onRetry: () => ref.invalidate(provider)),
        data: (course) => RefreshIndicator(
          color: _accent,
          onRefresh: () => ref.refresh(provider.future).then((_) {}, onError: (_) {}),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: [_Overview(course: course)],
          ),
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.course});

  final CourseDetail course;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (course.thumbnailUrl != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.network(
                course.thumbnailUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const ColoredBox(color: _accentWash),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          course.title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.3),
        ),
        if (course.teacherName != null) ...[
          const SizedBox(height: 4),
          Text('with ${course.teacherName}', style: const TextStyle(fontSize: 13, color: _muted)),
        ],
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: course.progressPercent.clamp(0, 100) / 100,
            minHeight: 6,
            color: _accent,
            backgroundColor: _border,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${course.lessonsCompleted} of ${course.lessonsTotal} lessons done · ${course.progressPercent}%',
          style: const TextStyle(fontSize: 12.5, color: _muted),
        ),
        if (course.nextLessonId != null) ...[
          const SizedBox(height: 16),
          _ContinueCard(course: course),
        ],
        const SizedBox(height: 22),
        if (course.sections.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Column(
              children: [
                Icon(Icons.video_library_outlined, size: 40, color: Color(0xFF9CA3AF)),
                SizedBox(height: 10),
                Text('No lessons yet', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
                SizedBox(height: 4),
                Text('Your teacher has not added lessons to this course yet.',
                    style: TextStyle(fontSize: 13, color: _muted), textAlign: TextAlign.center),
              ],
            ),
          )
        else ...[
          const Text('Chapters', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 10),
          for (final (i, section) in course.sections.indexed)
            _Section(
              courseId: course.id,
              index: i,
              section: section,
              done: course.completedLessonIds,
              nextLessonId: course.nextLessonId,
              // With no next lesson known, open the first chapter.
              current: course.nextLessonId == null
                  ? i == 0
                  : section.lessons.any((l) => l.id == course.nextLessonId),
            ),
        ],
      ],
    );
  }
}

/// The next lesson: one tap back into the course.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.course});

  final CourseDetail course;

  @override
  Widget build(BuildContext context) {
    void play() => context.push('/student/courses/${course.id}/lessons/${course.nextLessonId}');
    return Material(
      color: _accentWash,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: play,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              const Icon(Icons.play_circle_fill_rounded, color: _accent, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.lessonsCompleted == 0 ? 'START HERE' : 'CONTINUE',
                      style: const TextStyle(
                          fontSize: 10.5, fontWeight: FontWeight.w800, color: _accent, letterSpacing: 0.6),
                    ),
                    Text(
                      course.nextLessonTitle ?? 'Next lesson',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: play,
                style: FilledButton.styleFrom(backgroundColor: _accent),
                child: const Text('Play'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.courseId,
    required this.index,
    required this.section,
    required this.done,
    required this.current,
    this.nextLessonId,
  });

  final int courseId;
  final int index;
  final CurriculumSection section;
  final Set<int> done;
  final bool current;
  final int? nextLessonId;

  @override
  Widget build(BuildContext context) {
    final finished = section.lessons.where((l) => done.contains(l.id)).length;
    final complete = section.lessons.isNotEmpty && finished == section.lessons.length;
    final quizCount = section.quizzes.length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: current,
          leading: Icon(
            complete
                ? Icons.check_circle_rounded
                : (finished > 0 || current ? Icons.timelapse_rounded : Icons.circle_outlined),
            color: complete || current ? _accent : const Color(0xFF9CA3AF),
          ),
          iconColor: _accent,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (section.subject != null)
                Text(
                  section.subject!.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFD97706), letterSpacing: 0.5),
                ),
              Text('${index + 1}. ${section.title}',
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
              Text(
                  [
                    if (section.lessons.isNotEmpty) '$finished/${section.lessons.length} done',
                    if (quizCount > 0) '$quizCount ${quizCount == 1 ? 'test' : 'tests'}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: _muted)),
            ],
          ),
          children: [
            for (final lesson in section.lessons)
              ListTile(
                dense: true,
                leading: Icon(
                  done.contains(lesson.id)
                      ? Icons.check_circle_rounded
                      : lesson.fileType == 'simulation'
                      ? Icons.science_rounded
                      // PDFs and other resources open a file, not a player.
                      : lesson.fileType != null && lesson.fileType != 'video'
                      ? Icons.description_outlined
                      : (lesson.id == nextLessonId
                          ? Icons.play_circle_fill_rounded
                          : Icons.play_circle_outline_rounded),
                  color: done.contains(lesson.id) || lesson.id == nextLessonId ? _accent : _muted,
                ),
                title: Text(
                  lesson.title,
                  style: TextStyle(
                    fontSize: 14,
                    color: _ink,
                    fontWeight: lesson.id == nextLessonId ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                trailing: lesson.id == nextLessonId
                    ? const Text('Next', style: TextStyle(color: _accent, fontWeight: FontWeight.w800))
                    : null,
                onTap: () => context.push('/student/courses/$courseId/lessons/${lesson.id}'),
              ),
            for (final quiz in section.quizzes)
              ListTile(
                dense: true,
                leading: Icon(quiz.locked ? Icons.lock_outline_rounded : Icons.quiz_outlined,
                    color: quiz.locked ? _muted : const Color(0xFFD97706)),
                title: Text(quiz.title,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: quiz.locked ? _muted : _ink)),
                trailing: const Text('Test', style: TextStyle(fontSize: 12, color: _muted, fontWeight: FontWeight.w700)),
                onTap: () => quiz.locked
                    ? ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(quiz.lockReason == 'drip'
                            ? "This test isn't open yet."
                            : 'This test opens once you have full access to the course.')))
                    : context.push('/student/exams/${quiz.quizId}'),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
