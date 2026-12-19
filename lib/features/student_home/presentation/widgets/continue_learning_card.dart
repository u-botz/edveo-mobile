import 'package:edveo/features/student_home/data/models/continue_learning_item_model.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/widgets/course_cover.dart';
import '../../../../core/widgets/workspace_widgets.dart';

class ContinueLearningCard extends StatelessWidget {
  const ContinueLearningCard({super.key, required this.item});
  final ContinueLearningItemModel item;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 260,
    child: WorkspaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.push('/student/courses/${item.courseId}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CourseCover(url: item.thumbnailUrl, aspectRatio: 2.15),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        letterSpacing: -.2,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${item.lessonsCompleted} of ${item.lessonsTotal} lessons complete',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF686978),
                      ),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (item.progressPercent / 100).clamp(0, 1),
                      minHeight: 4,
                      color: workspaceBlue,
                      backgroundColor: const Color(0xFFEDEBF6),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      children: [
                        Icon(
                          Icons.play_circle_fill_rounded,
                          color: workspaceBlue,
                          size: 22,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Continue learning',
                            style: TextStyle(
                              fontSize: 13,
                              color: workspaceBlue,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
