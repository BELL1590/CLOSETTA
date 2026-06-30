import 'package:flutter/material.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../closet_filter_logic.dart';

/// クローゼットのフィルター（Phase 5.19）。
/// カテゴリ → （選択時のみ）サブカテゴリ → シーズン の横スクロール FilterChip 群。
class ClosetFilterBar extends StatelessWidget {
  final String? selectedCategory; // null = すべて
  final String? selectedSubcategory; // null = すべて
  final String selectedSeason; // kClosetSeasonAll = すべて
  final ValueChanged<String?> onCategory;
  final ValueChanged<String?> onSubcategory;
  final ValueChanged<String> onSeason;

  const ClosetFilterBar({
    super.key,
    required this.selectedCategory,
    required this.selectedSubcategory,
    required this.selectedSeason,
    required this.onCategory,
    required this.onSubcategory,
    required this.onSeason,
  });

  static const List<String> _seasonOptions = [
    kClosetSeasonAll,
    ...AppConstants.seasons, // 春/夏/秋/冬/オールシーズン（既存のseason値を使用）
  ];

  @override
  Widget build(BuildContext context) {
    final subs = WardrobeTaxonomy.subcategoriesOf(selectedCategory);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // カテゴリ
        _chipRow([
          _chip('すべて', selectedCategory == null, () => onCategory(null)),
          for (final c in WardrobeTaxonomy.categories)
            _chip(c.label, selectedCategory == c.value,
                () => onCategory(c.value)),
        ]),
        // サブカテゴリ（特定カテゴリ選択時のみ表示）
        if (selectedCategory != null && subs.isNotEmpty) ...[
          const SizedBox(height: 4),
          _chipRow([
            _chip('すべて', selectedSubcategory == null,
                () => onSubcategory(null)),
            for (final s in subs)
              _chip(s.label, selectedSubcategory == s.value,
                  () => onSubcategory(s.value)),
          ]),
        ],
        // シーズン
        const SizedBox(height: 4),
        _chipRow([
          for (final season in _seasonOptions)
            _chip(season, selectedSeason == season, () => onSeason(season)),
        ]),
      ],
    );
  }

  Widget _chipRow(List<Widget> chips) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final c in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(child: c),
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
