import 'package:flutter/material.dart';
import 'package:edveo/features/courses/data/models/course_model.dart';
import '../../../../../core/utils/rupee_formatter.dart';
import '../../../../../core/widgets/course_cover.dart';
import '../../../../../core/widgets/workspace_widgets.dart';

class CourseCard extends StatelessWidget {
  const CourseCard({
    super.key,
    required this.course,
    required this.onManage,
    required this.onContinueEditing,
  });
  final CourseModel course;
  final VoidCallback onManage, onContinueEditing;

  @override
  Widget build(BuildContext context) {
    final archived = course.status == CourseStatus.archived;
    final draft = course.status == CourseStatus.draft;
    final label = switch (course.status) {
      CourseStatus.published => 'Published',
      CourseStatus.draft => 'Draft',
      CourseStatus.archived => 'Archived',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: WorkspaceCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CourseCover(url: course.thumbnailUrl),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: course.status == CourseStatus.published
                              ? const Color(0xFFEAF5EE)
                              : const Color(0xFFF0F0F5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: course.status == CourseStatus.published
                                ? const Color(0xFF23745A)
                                : const Color(0xFF686978),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    course.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 19,
                      height: 1.35,
                      letterSpacing: -.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${course.lessonCount} lessons · ${course.studentCount} learners',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF686978),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    course.priceAmount == 0
                        ? 'Free'
                        : formatRupees(course.priceAmount),
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (course.status == CourseStatus.published) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${course.avgCompletionPercent}% average completion',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF686978),
                      ),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (course.avgCompletionPercent / 100).clamp(0, 1),
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(9),
                      color: workspaceBlue,
                      backgroundColor: const Color(0xFFEDEBF6),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: archived
                          ? null
                          : draft
                          ? onContinueEditing
                          : onManage,
                      icon: Icon(
                        draft ? Icons.edit_outlined : Icons.tune_rounded,
                        size: 18,
                      ),
                      label: Text(
                        draft
                            ? 'Continue editing'
                            : archived
                            ? 'Archived'
                            : 'Manage course',
                      ),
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
