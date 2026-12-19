import 'package:flutter/material.dart';
import 'package:edveo/features/courses/data/models/course_model.dart';

class CourseFilterTabs extends StatelessWidget {
  const CourseFilterTabs({
    super.key,
    required this.activeFilter,
    required this.counts,
    required this.onFilterChanged,
  });
  final CourseStatus? activeFilter;
  final Map<CourseStatus?, int> counts;
  final ValueChanged<CourseStatus?> onFilterChanged;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      children: [
        for (final entry in <CourseStatus?, String>{
          null: 'All',
          CourseStatus.published: 'Published',
          CourseStatus.draft: 'Draft',
          CourseStatus.archived: 'Archived',
        }.entries)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              showCheckmark: false,
              selected: activeFilter == entry.key,
              onSelected: (_) => onFilterChanged(entry.key),
              label: Text('${entry.value}  ${counts[entry.key] ?? 0}'),
              selectedColor: const Color(0xFF171820),
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: activeFilter == entry.key
                    ? Colors.white
                    : const Color(0xFF686978),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: activeFilter == entry.key
                      ? const Color(0xFF171820)
                      : const Color(0xFFE8E8EF),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
