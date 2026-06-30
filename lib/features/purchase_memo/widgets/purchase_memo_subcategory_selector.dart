import 'package:flutter/material.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';

/// 購入予定メモのサブカテゴリ選択（Phase 5.22）。
/// - カテゴリ未選択時は非表示（呼び出し側で出し分け or 本widgetが空を返す）。
/// - 候補は WardrobeTaxonomy 由来（自由記述は不可）。
/// - 「未設定」(null)可。既存の未知値は「○○（その他）」として残す。
class PurchaseMemoSubcategorySelector extends StatelessWidget {
  final String? category;
  final String? value;
  final ValueChanged<String?> onChanged;

  const PurchaseMemoSubcategorySelector({
    super.key,
    required this.category,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // カテゴリ未選択・候補なしのカテゴリでは非表示。
    final options = WardrobeTaxonomy.subcategoriesOf(category);
    if (category == null || options.isEmpty) {
      return const SizedBox.shrink();
    }
    final values = options.map((o) => o.value).toList();
    final hasUnknown =
        value != null && value!.isNotEmpty && !values.contains(value);
    return DropdownButtonFormField<String?>(
      key: ValueKey('memo-sub-$category-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'サブカテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('未設定')),
        for (final o in options)
          DropdownMenuItem<String?>(value: o.value, child: Text(o.label)),
        if (hasUnknown)
          DropdownMenuItem<String?>(value: value, child: Text('$value（その他）')),
      ],
      onChanged: onChanged,
    );
  }
}
