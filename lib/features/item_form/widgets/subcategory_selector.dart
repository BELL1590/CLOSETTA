import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import 'item_form_parts.dart';

/// サブカテゴリ選択（Phase UI-3 §8.2）。
///
/// - 選択中の大カテゴリ配下の候補だけをピル型チップで表示する。
/// - 「未設定」を許可（value=null）。
/// - 既存データの未知の値は「○○（その他）」として残し、消さない。
/// - サブカテゴリを持たないカテゴリでは案内文だけを出す。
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

  static const noneKey = Key('itemFormSubcategory:none');
  static Key chipKey(String sub) => Key('itemFormSubcategory:$sub');

  @override
  Widget build(BuildContext context) {
    final options = WardrobeTaxonomy.subcategoriesOf(mainCategory);
    if (options.isEmpty) {
      return const Text(
        'このカテゴリにはサブカテゴリがありません',
        style: TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
      );
    }
    final values = options.map((o) => o.value).toList();
    final hasUnknown =
        value != null && value!.isNotEmpty && !values.contains(value);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ClosettaOptionChip(
          key: noneKey,
          label: '未設定',
          selected: value == null,
          onTap: () => onChanged(null),
        ),
        for (final o in options)
          ClosettaOptionChip(
            key: chipKey(o.value),
            label: o.label,
            selected: value == o.value,
            onTap: () => onChanged(o.value),
          ),
        if (hasUnknown)
          ClosettaOptionChip(
            key: chipKey(value!),
            label: '$value（その他）',
            selected: true,
            onTap: () => onChanged(value),
          ),
      ],
    );
  }
}
