import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/courses/presentation/lesson_video.dart';
import 'package:flutter_test/flutter_test.dart';

// Shapes follow backend GetStudentCourseDetailUseCase and GetStudentLessonDetailUseCase.
void main() {
  test('course detail reads subjects, loose chapters, progress and skips empty chapters', () {
    final c = CourseDetail.fromJson({
      'course': {'id': 7, 'title': 'Physics', 'teacher_name': 'Asha', 'lessons_total': 3},
      'progress': {
        'progress_percent': 33,
        'lessons_completed': 1,
        'completed_lesson_ids': [11, '12x'],
        'next_lesson_id': '12',
        'next_lesson_title': 'Friction',
      },
      'curriculum': {
        'subjects': [
          {
            'title': 'Mechanics',
            'chapters': [
              {'title': 'Motion', 'lessons': [{'id': 11, 'title': 'Speed'}, {'id': 12, 'title': 'Friction'}]},
              {'title': 'Empty', 'lessons': []},
            ],
          },
        ],
        'chapters': [
          {'title': 'Extras', 'lessons': [{'id': 13, 'title': 'Revision'}]},
        ],
      },
    });

    expect(c.id, 7);
    expect(c.nextLessonId, 12);
    expect(c.completedLessonIds, {11});
    expect(c.sections.map((s) => s.title), ['Motion', 'Extras']);
    expect(c.sections.first.subject, 'Mechanics');
    expect(c.sections.last.subject, isNull);
  });

  test('lesson picks the player from video_type and playback_url', () {
    Lesson lesson(String? type, String? url) => Lesson.fromJson({
          'lesson': {'id': 1, 'title': 'L', 'video_type': type, 'playback_url': url},
          'chapter': {'id': 4, 'title': 'C'},
          'is_completed': 1,
          'next_lesson': null,
        });

    expect(lesson('bunny', 'https://x/playlist.m3u8').kind, VideoKind.hls);
    expect(lesson('youtube', 'abc').kind, VideoKind.youtube);
    expect(lesson('vimeo', 'https://vimeo.com/1').kind, VideoKind.vimeo);
    expect(lesson('bunny', null).kind, VideoKind.none);
    // A simulation stays one even with no page (archived): the screen says it is no longer available.
    expect(lesson('simulation', 'https://app.edveo.co/simulations/ray-optics/index.html').kind, VideoKind.simulation);
    expect(lesson('simulation', null).kind, VideoKind.simulation);
    expect(lesson(null, null).isCompleted, isTrue);
    expect(lesson(null, null).nextLessonId, isNull);
  });

  test('HLS master playlist gives qualities best first', () {
    const playlist = '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360\n360p/video.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720\n720p/video.m3u8\n';
    final q = parseHlsVariants(playlist, Uri.parse('https://cdn.example/v/playlist.m3u8'));
    expect(q.map((v) => v.label), ['720p', '360p']);
    expect(q.first.url, 'https://cdn.example/v/720p/video.m3u8');
  });

  test('outline quizzes land in their chapter; mock tests get their own section', () {
    final course = CourseDetail.fromJson({
      'curriculum': {
        'chapters': [
          {'id': 7, 'title': 'Motion', 'lessons': [{'id': 1, 'title': 'Intro'}]},
          {'id': 8, 'title': 'Empty', 'lessons': []},
        ],
      },
    }, outline: {
      'chapters': [
        {
          'id': 7,
          'lessons': [
            {'kind': 'file', 'id': 1, 'linked_quiz': {'quiz_id': 50, 'title': 'Intro check', 'locked': false}},
            {'kind': 'quiz', 'quiz_id': 51, 'title': 'Motion test', 'locked': true, 'lock_reason': 'drip'},
            {'kind': 'quiz', 'quiz_id': 51, 'title': 'Motion test'}, // same quiz twice: shown once
          ],
        },
        {'id': -100, 'title': 'Mock Tests', 'lessons': [{'kind': 'quiz', 'quiz_id': 60, 'title': 'Mock 1'}]},
      ],
    });

    expect(course.sections.map((s) => s.title), ['Motion', 'Mock Tests']); // 'Empty' has nothing
    expect(course.sections[0].quizzes.map((q) => q.quizId), [50, 51]);
    expect(course.sections[0].quizzes[1].lockReason, 'drip');
    expect(course.sections[1].lessons, isEmpty);
    expect(course.sections[1].quizzes.single.title, 'Mock 1');
  });

  test('a report that failed to send is carried by the next one', () {
    const t = Duration(seconds: 100);
    final w = WatchTracker()
      ..update(Duration.zero, t, playing: true)
      ..update(const Duration(seconds: 5), t, playing: true)
      ..update(const Duration(seconds: 10), t, playing: true)
      ..update(const Duration(seconds: 50), t, playing: true) // seek: closes 0–10
      ..update(const Duration(seconds: 55), t, playing: true);
    final failed = w.take('x')!;
    expect(failed['segments'], [
      [0, 10],
    ]);
    w.giveBack(failed);
    final next = w.take('x')!;
    expect(next['segments'], [
      [0, 10],
      [50, 55],
    ]);
    expect(next['position_seconds'], 55);
    expect(w.take('x'), isNull);
  });
}
