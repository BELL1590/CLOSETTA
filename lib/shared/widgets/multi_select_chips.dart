import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// 複数選択チップ群（オンボーディング・ItemForm 等で再利用）
class MultiSelectChips extends StatelessWidget {
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  const MultiSelectChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((o) {
        final isSelected = selected.contains(o);
        return FilterChip(
          label: Text(o),
          selected: isSelected,
          onSelected: (_) => onToggle(o),
          checkmarkColor: AppColors.primaryDark,
        );
      }).toList(),
    );
  }
}

/// 単一選択チップ群
class SingleSelectChips extends StatelessWidget {
  final List<String> options;
  final String? selected;
  final ValueChanged<String> onSelect;

  const SingleSelectChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((o) {
        return ChoiceChip(
          label: Text(o),
          selected: selected == o,
          onSelected: (_) => onSelect(o),
        );
      }).toList(),
    );
  }
}
