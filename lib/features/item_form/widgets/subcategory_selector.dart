import 'package:flutter/material.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';

/// サブカテゴリ選択（Phase 5.19）。
/// - 大カテゴリに紐づくサブカテゴリ候補から選ぶ（自由記述は不可）。
/// - 「未設定」を許可（value=null）。
/// - 既存データの未知の値は「○○（その他）」として表示し、消さない。
class SubcategorySelector extends StatelessWidget {
  final String mainCategory;
  final String? value;
  final ValueChanged<String?> onChanged;

  const SubcategorySelector({
    super.key,
    required this.mainCategory,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final options = WardrobeTaxonomy.subcategoriesOf(mainCategory);
    final values = options.map((o) => o.value).toList();
    final hasUnknown =
        value != null && value!.isNotEmpty && !values.contains(value);

    return DropdownButtonFormField<String?>(
      // 大カテゴリ・選択値が変わったら FormField を作り直して確実に同期する。
      key: ValueKey('sub-$mainCategory-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'サブカテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('未設定')),
        for (final o in options)
          DropdownMenuItem<String?>(value: o.value, child: Text(o.label)),
        if (hasUnknown)
          DropdownMenuItem<String?>(
              value: value, child: Text('$value（その他）')),
      ],
      onChanged: onChanged,
    );
  }
}
