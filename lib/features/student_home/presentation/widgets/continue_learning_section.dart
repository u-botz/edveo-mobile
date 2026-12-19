import 'package:edveo/features/student_home/data/models/continue_learning_item_model.dart';
import 'package:edveo/features/student_home/presentation/widgets/continue_learning_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../student/presentation/student_shell.dart';

/// BR-STU-HOME-014: when [items] is empty the entire section is hidden —
/// no header, no empty row, no placeholder text.
class ContinueLearningSection extends ConsumerWidget {
  final List<ContinueLearningItemModel> items;

  const ContinueLearningSection({super.key, required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Continue learning',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(studentShellTabProvider.notifier).state = 1,
                child: const Text('View all'),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 300 + (MediaQuery.textScalerOf(context).scale(17) - 17) * 7,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length > 4
                ? 4
                : items.length, // BR-STU-HOME-014: max 4
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) =>
                ContinueLearningCard(item: items[index]),
          ),
        ),
      ],
    );
  }
}
