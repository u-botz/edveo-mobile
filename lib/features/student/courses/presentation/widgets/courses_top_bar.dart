import 'package:edveo/features/courses/data/models/student_course_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CoursesTopBar extends StatelessWidget {
  final AsyncValue<List<StudentCourseModel>> coursesAsync;

  const CoursesTopBar({super.key, required this.coursesAsync});

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final count = coursesAsync.valueOrNull?.length;
    final countLabel = count != null
        ? '$count ${count == 1 ? 'course' : 'courses'} in your library'
        : 'Your course library';

    return Container(
      color: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, topPadding + 14, 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Count + title
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        countLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF686978),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'My learning',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                          letterSpacing: -0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: const Color(0xFFE5E7EB)),
        ],
      ),
    );
  }
}
