import 'package:flutter/material.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';

/// メインカテゴリ選択（ドロップダウン）。候補は WardrobeTaxonomy。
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
    final values = WardrobeTaxonomy.categoryValues;
    // 既存データに未知の大カテゴリがあってもクラッシュしないよう候補に補う。
    final hasUnknown = value.isNotEmpty && !values.contains(value);
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'メインカテゴリ'),
      items: [
        for (final c in WardrobeTaxonomy.categories)
          DropdownMenuItem(value: c.value, child: Text(c.label)),
        if (hasUnknown) DropdownMenuItem(value: value, child: Text(value)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
