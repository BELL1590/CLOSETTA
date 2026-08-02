import 'package:flutter/material.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';

/// 購入予定メモのカテゴリ選択（Phase 5.22）。
/// クローゼットと同じ WardrobeTaxonomy を流用。任意項目のため「未設定」(null)可。
/// 既存の未知カテゴリ値はクラッシュさせず候補に補って表示する。
class PurchaseMemoCategorySelector extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;

  const PurchaseMemoCategorySelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final values = WardrobeTaxonomy.categoryValues;
    final hasUnknown =
        value != null && value!.isNotEmpty && !values.contains(value);
    return DropdownButtonFormField<String?>(
      key: ValueKey('memo-cat-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'カテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('未設定')),
        for (final c in WardrobeTaxonomy.categories)
          DropdownMenuItem<String?>(value: c.value, child: Text(c.label)),
        if (hasUnknown)
          DropdownMenuItem<String?>(value: value, child: Text('$value（その他）')),
      ],
      onChanged: onChanged,
    );
  }
}
