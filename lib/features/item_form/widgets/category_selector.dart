import 'package:flutter/material.dart';

import '../../../shared/data/wardrobe_taxonomy.dart';
import 'item_form_parts.dart';

/// メインカテゴリ選択（Phase UI-3 §8.1）。
///
/// 横スクロールのピル型チップ。候補は [WardrobeTaxonomy]（新設・改名しない）。
/// 既存データに未知の大カテゴリがあってもクラッシュせず、末尾に残す。
class CategorySelector extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const CategorySelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static Key chipKey(String category) => Key('itemFormCategory:$category');

  @override
  Widget build(BuildContext context) {
    final values = WardrobeTaxonomy.categoryValues;
    final hasUnknown = value.isNotEmpty && !values.contains(value);

    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        children: [
          for (final c in WardrobeTaxonomy.categories) ...[
            ClosettaOptionChip(
              key: chipKey(c.value),
              label: c.label,
              selected: value == c.value,
              onTap: () => onChanged(c.value),
            ),
            const SizedBox(width: 8),
          ],
          if (hasUnknown)
            ClosettaOptionChip(
              key: chipKey(value),
              label: value,
              selected: true,
              onTap: () => onChanged(value),
            ),
        ],
      ),
    );
  }
}
