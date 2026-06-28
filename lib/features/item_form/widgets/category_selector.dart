import 'package:flutter/material.dart';
import '../../../core/constants/category_constants.dart';

/// メインカテゴリ選択（ドロップダウン）
class CategorySelector extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const CategorySelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'メインカテゴリ'),
      items: CategoryConstants.mainCategories
          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
          .toList(),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
