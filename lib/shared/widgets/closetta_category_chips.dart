import 'package:flutter/material.dart';

import '../../core/theme/closetta_brand.dart';
import '../data/wardrobe_taxonomy.dart';

/// カテゴリの横スクロールチップ（Phase UI-2 §6 / UI-5 §14）。
///
/// カテゴリ定義は [WardrobeTaxonomy] を単一の出典とし、名称の新設・改名はしない。
/// 選択中は primary（文字は白）、未選択は primarySoft。
class ClosettaCategoryChips extends StatelessWidget {
  const ClosettaCategoryChips({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  /// null = すべて
  final String? selected;
  final ValueChanged<String?> onSelect;

  static const listKey = Key('closettaCategoryChips');
  static Key chipKey(String? category) =>
      Key('closettaCategoryChip:${category ?? 'all'}');

  @override
  Widget build(BuildContext context) {
    const categories = WardrobeTaxonomy.categories;
    return SizedBox(
      height: 52,
      child: ListView(
        key: listKey,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          _chip(null, 'すべて'),
          for (final c in categories) ...[
            const SizedBox(width: 8),
            _chip(c.value, c.label),
          ],
        ],
      ),
    );
  }

  /// ピル型チップ。タップ領域を 44px 確保する（§12）。
  Widget _chip(String? value, String label) {
    final isSelected = selected == value;
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        key: chipKey(value),
        color: isSelected ? ClosettaBrand.primary : ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(value),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : ClosettaBrand.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
