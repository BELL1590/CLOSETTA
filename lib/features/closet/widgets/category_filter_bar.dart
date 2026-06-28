import 'package:flutter/material.dart';
import '../../../core/constants/category_constants.dart';

/// クローゼットのカテゴリフィルタ（横スクロールチップ）
class CategoryFilterBar extends StatelessWidget {
  final String? selected; // null = すべて
  final ValueChanged<String?> onSelected;

  const CategoryFilterBar({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    const tabs = CategoryConstants.filterTabs;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final label = tabs[i];
          final value = i == 0 ? null : label;
          return Center(
            child: ChoiceChip(
              label: Text(label),
              selected: selected == value,
              onSelected: (_) => onSelected(value),
            ),
          );
        },
      ),
    );
  }
}
