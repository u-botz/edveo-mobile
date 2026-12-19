import 'package:flutter/material.dart';

class FilterChipRow extends StatelessWidget {
  const FilterChipRow({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.counts,
  });
  final String selected;
  final ValueChanged<String> onSelect;
  final Map<String, int> counts;
  static const _filters = [
    (value: 'all', label: 'All'),
    (value: 'in_progress', label: 'In progress'),
    (value: 'completed', label: 'Completed'),
  ];
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      child: Row(
        children: [
          for (final filter in _filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                selected: selected == filter.value,
                onSelected: (_) => onSelect(filter.value),
                label: Text('${filter.label}  ${counts[filter.value] ?? 0}'),
                selectedColor: const Color(0xFF171820),
                backgroundColor: Colors.white,
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected == filter.value
                      ? Colors.white
                      : const Color(0xFF686978),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: selected == filter.value
                        ? const Color(0xFF171820)
                        : const Color(0xFFE8E8EF),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
