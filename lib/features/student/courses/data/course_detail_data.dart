import 'package:dio/dio.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Ported from edufill-app/lib/features/courses/courses_data.dart: same backend endpoints.

/// Loose JSON readers: the API sends ints as strings in places and omits keys freely.
abstract final class J {
  static Map<String, dynamic> map(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};
  static List<Map<String, dynamic>> list(Object? v) =>
      v is List ? v.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList() : const [];
  static int? intOrNull(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
  static int integer(Object? v) => intOrNull(v) ?? 0;
  static String? strOrNull(Object? v) => v == null || '$v'.isEmpty ? null : '$v';
  static String str(Object? v, [String fallback = '']) => strOrNull(v) ?? fallback;
  static bool boolean(Object? v) => v == true || v == 1 || v == '1' || v == 'true';
}

/// The server's message for a failed call, or a plain fallback.
String apiMessage(Object error) {
  if (error is DioException) {
    final body = J.map(error.response?.data);
    final message = J.strOrNull(J.map(body['error'])['message']) ?? J.strOrNull(body['message']);
    if (message != null) return message;
    if (error.response == null) return 'No internet connection. Try again.';
  }
  return 'Something went wrong. Try again.';
}

class LessonRef {
  const LessonRef({required this.id, required this.title, this.fileType});

  final int id;
  final String title;

  /// `video`, `pdf`, … or `simulation` (an interactive page from Edveo).
  final String? fileType;
}

/// A quiz placed in a course chapter, from the website's course outline.
class CourseQuiz {
  const CourseQuiz({required this.quizId, required this.title, this.locked = false, this.lockReason});

  final int quizId;
  final String title;
  final bool locked;

  /// `drip` (not open yet) or `payment` (needs full course access).
  final String? lockReason;
}

/// One chapter, labelled with its subject when the course has subjects.
class CurriculumSection {
  const CurriculumSection({required this.title, this.subject, required this.lessons, this.quizzes = const []});

  final String title;
  final String? subject;
  final List<LessonRef> lessons;
  final List<CourseQuiz> quizzes;
}

/// Quizzes per chapter id from `GET /api/tenant/courses/{id}/full-outline` (the website's course
/// player): quizzes placed in a chapter, and quizzes pinned to one of its lessons. Negative ids are
/// the outline's own "Mock Tests" / "Previous Year Questions" chapters.
({Map<int, List<CourseQuiz>> byChapter, List<(String, List<CourseQuiz>)> extra}) outlineQuizzes(
    Map<String, dynamic> outline) {
  CourseQuiz quizOf(Map<String, dynamic> q) => CourseQuiz(
        quizId: J.integer(q['quiz_id']),
        title: J.str(q['title'], 'Quiz'),
        locked: J.boolean(q['locked']),
        lockReason: J.strOrNull(q['lock_reason']),
      );
  final byChapter = <int, List<CourseQuiz>>{};
  final extra = <(String, List<CourseQuiz>)>[];
  for (final chapter in J.list(outline['chapters'])) {
    final seen = <int>{};
    final quizzes = <CourseQuiz>[
      for (final l in J.list(chapter['lessons']))
        for (final q in [if (l['kind'] == 'quiz') l, J.map(l['linked_quiz'])])
          if (J.integer(q['quiz_id']) > 0 && seen.add(J.integer(q['quiz_id']))) quizOf(q),
    ];
    if (quizzes.isEmpty) continue;
    final id = J.integer(chapter['id']);
    id < 0 ? extra.add((J.str(chapter['title'], 'Tests'), quizzes)) : byChapter[id] = quizzes;
  }
  return (byChapter: byChapter, extra: extra);
}

/// `GET /api/mobile/student/courses/{id}`: the course, the student's progress and the curriculum.
class CourseDetail {
  const CourseDetail({
    required this.id,
    required this.title,
    this.thumbnailUrl,
    this.teacherName,
    required this.lessonsTotal,
    required this.progressPercent,
    required this.lessonsCompleted,
    required this.completedLessonIds,
    this.nextLessonId,
    this.nextLessonTitle,
    required this.sections,
  });

  /// [outline] is the website's course outline; only its quizzes are used.
  factory CourseDetail.fromJson(Map<String, dynamic> data, {Map<String, dynamic> outline = const {}}) {
    final course = J.map(data['course']);
    final progress = J.map(data['progress']);
    final curriculum = J.map(data['curriculum']);
    final quizzes = outlineQuizzes(outline);

    List<LessonRef> lessonsOf(Map<String, dynamic> chapter) => J
        .list(chapter['lessons'])
        .map((l) => LessonRef(id: J.integer(l['id']), title: J.str(l['title'], 'Lesson'), fileType: J.strOrNull(l['file_type'])))
        .toList();

    CurriculumSection sectionOf(Map<String, dynamic> chapter, [String? subject]) => CurriculumSection(
          title: J.str(chapter['title'], 'Chapter'),
          subject: subject,
          lessons: lessonsOf(chapter),
          quizzes: quizzes.byChapter[J.integer(chapter['id'])] ?? const [],
        );

    final sections = <CurriculumSection>[
      for (final subject in J.list(curriculum['subjects']))
        for (final chapter in J.list(subject['chapters'])) sectionOf(chapter, J.strOrNull(subject['title'])),
      for (final chapter in J.list(curriculum['chapters'])) sectionOf(chapter),
      for (final (title, list) in quizzes.extra) CurriculumSection(title: title, lessons: const [], quizzes: list),
    ];

    final ids = progress['completed_lesson_ids'];
    return CourseDetail(
      id: J.integer(course['id']),
      title: J.str(course['title'], 'Course'),
      thumbnailUrl: J.strOrNull(course['thumbnail_url']),
      teacherName: J.strOrNull(course['teacher_name']),
      lessonsTotal: J.integer(course['lessons_total']),
      progressPercent: J.integer(progress['progress_percent']),
      lessonsCompleted: J.integer(progress['lessons_completed']),
      completedLessonIds: ids is List ? ids.map(J.intOrNull).whereType<int>().toSet() : <int>{},
      nextLessonId: J.intOrNull(progress['next_lesson_id']),
      nextLessonTitle: J.strOrNull(progress['next_lesson_title']),
      sections: sections.where((s) => s.lessons.isNotEmpty || s.quizzes.isNotEmpty).toList(),
    );
  }

  final int id;
  final String title;
  final String? thumbnailUrl;
  final String? teacherName;
  final int lessonsTotal;
  final int progressPercent;
  final int lessonsCompleted;
  final Set<int> completedLessonIds;
  final int? nextLessonId;
  final String? nextLessonTitle;
  final List<CurriculumSection> sections;
}

/// How a lesson's video plays. `hls` is the native player: R2 video links (MP4 or HLS).
/// `simulation`: an interactive page from Edveo, shown in a web view.
enum VideoKind { hls, youtube, vimeo, simulation, none }

/// `GET /api/mobile/student/courses/{c}/lessons/{l}`.
class Lesson {
  const Lesson({
    required this.id,
    required this.title,
    this.description,
    required this.kind,
    this.playbackUrl,
    this.chapterId,
    this.chapterTitle,
    this.teacherName,
    this.fileType = 'video',
    required this.isCompleted,
    this.nextLessonId,
    this.nextLessonTitle,
  });

  factory Lesson.fromJson(Map<String, dynamic> data) {
    final lesson = J.map(data['lesson']);
    final chapter = J.map(data['chapter']);
    final next = J.map(data['next_lesson']);
    final url = J.strOrNull(lesson['playback_url']);
    return Lesson(
      id: J.integer(lesson['id']),
      title: J.str(lesson['title'], 'Lesson'),
      description: J.strOrNull(lesson['description']),
      fileType: J.str(lesson['file_type'], 'video'),
      // A simulation with no url is one Edveo archived: the screen says it is no longer available.
      kind: J.str(lesson['video_type'], '') == 'simulation'
          ? VideoKind.simulation
          : url == null
          ? VideoKind.none
          : switch (J.str(lesson['video_type'], 'hls')) {
              'youtube' => VideoKind.youtube,
              'vimeo' => VideoKind.vimeo,
              _ => VideoKind.hls,
            },
      playbackUrl: url,
      chapterId: J.intOrNull(chapter['id']),
      chapterTitle: J.strOrNull(chapter['title']),
      teacherName: J.strOrNull(data['teacher_name']),
      isCompleted: J.boolean(data['is_completed']),
      nextLessonId: J.intOrNull(next['id']),
      nextLessonTitle: J.strOrNull(next['title']),
    );
  }

  final int id;
  final String title;
  final String? description;
  final VideoKind kind;
  final String? playbackUrl;
  final int? chapterId;
  final String? chapterTitle;
  final String? teacherName;
  final bool isCompleted;
  final String fileType;
  final int? nextLessonId;
  final String? nextLessonTitle;
}

/// The app's authenticated Dio (base `https://api.edveo.co`, bearer token, refresh on 401).
final studentDioProvider = Provider<Dio>((ref) => ref.read(apiClientProvider).dio);

Future<Object?> _get(Dio dio, String path) async =>
    J.map((await dio.get<Object?>(path)).data)['data'];

final courseDetailProvider = FutureProvider.autoDispose.family<CourseDetail, int>((ref, id) async {
  final dio = ref.read(studentDioProvider);
  // The outline only adds quizzes: if it can't be had, the course still opens without them.
  Future<Object?> outline() =>
      _get(dio, '/api/tenant/courses/$id/full-outline').then<Object?>((v) => v, onError: (Object _) => null);
  final (detail, quizzes) = await (_get(dio, '/api/mobile/student/courses/$id'), outline()).wait;
  return CourseDetail.fromJson(J.map(detail), outline: J.map(quizzes));
});

typedef LessonKey = ({int courseId, int lessonId});

final lessonProvider = FutureProvider.autoDispose.family<Lesson, LessonKey>((ref, key) async {
  final path = '/api/mobile/student/courses/${key.courseId}/lessons/${key.lessonId}';
  return Lesson.fromJson(J.map(await _get(ref.read(studentDioProvider), path)));
});

/// Marks a lesson done or not done. Returns the new state.
Future<bool> toggleLessonComplete(Dio dio, int courseId, int lessonId) async {
  final res = await dio.post<Object?>('/api/mobile/student/courses/$courseId/lessons/$lessonId/toggle-complete');
  return J.boolean(J.map(J.map(res.data)['data'])['completed']);
}
