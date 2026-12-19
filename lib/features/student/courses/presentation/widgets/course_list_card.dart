import 'package:edveo/features/courses/data/models/student_course_model.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../../core/widgets/course_cover.dart';
import '../../../../../core/widgets/workspace_widgets.dart';

class CourseListCard extends StatelessWidget {
  const CourseListCard({super.key, required this.course});
  final StudentCourseModel course;
  @override
  Widget build(BuildContext context) {
    final unavailable = course.availabilityBadge == 'unavailable';
    final action = unavailable
        ? 'View course details'
        : course.isCompleted
        ? 'Review course'
        : course.progressPercent > 0
        ? 'Continue learning'
        : 'Start learning';
    void open() => context.push('/student/courses/${course.courseId}');
    return WorkspaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                CourseCover(url: course.thumbnailUrl),
                if (unavailable)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black54,
                      child: Center(
                        child: const Icon(
                          Icons.lock_outline_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                  ),
                if (course.categoryTitle?.isNotEmpty == true)
                  Positioned(
                    left: 14,
                    bottom: 14,
                    right: 14,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          course.categoryTitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    course.title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.3,
                      height: 1.35,
                    ),
                  ),
                  if (course.teacherName?.isNotEmpty == true) ...[
                    const SizedBox(height: 6),
                    Text(
                      'By ${course.teacherName}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF686978),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    unavailable
                        ? 'This course is currently unavailable'
                        : '${course.lessonsCompleted} of ${course.lessonsTotal} lessons complete · ${course.progressPercent}%',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF686978),
                      height: 1.5,
                    ),
                  ),
                  if (!unavailable) ...[
                    const SizedBox(height: 9),
                    LinearProgressIndicator(
                      value: (course.progressPercent / 100).clamp(0, 1),
                      minHeight: 4,
                      color: workspaceBlue,
                      backgroundColor: const Color(0xFFEDEBF6),
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: open,
                      icon: Icon(
                        unavailable
                            ? Icons.info_outline
                            : course.isCompleted
                            ? Icons.replay_rounded
                            : Icons.play_arrow_rounded,
                        size: 20,
                      ),
                      label: Text(action),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
