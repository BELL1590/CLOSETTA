import 'package:flutter/material.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../closet_filter_logic.dart';

/// クローゼットのフィルター（Phase 5.20）。
/// 横スライドの FilterChip をやめ、プルダウン（Dropdown）に変更。
/// 2列グリッド風に配置：
///   カテゴリ      サブカテゴリ
///   シーズン      並び替え
/// サブカテゴリはカテゴリが「すべて」のときは非表示。
class ClosetFilterBar extends StatelessWidget {
  final String? selectedCategory; // null = すべて
  final String? selectedSubcategory; // null = すべて
  final String selectedSeason; // kClosetSeasonAll = すべて
  final ClosetSort selectedSort;
  final ValueChanged<String?> onCategory;
  final ValueChanged<String?> onSubcategory;
  final ValueChanged<String> onSeason;
  final ValueChanged<ClosetSort> onSort;

  const ClosetFilterBar({
    super.key,
    required this.selectedCategory,
    required this.selectedSubcategory,
    required this.selectedSeason,
    required this.selectedSort,
    required this.onCategory,
    required this.onSubcategory,
    required this.onSeason,
    required this.onSort,
  });

  // テスト・実機での識別用キー
  static const categoryKey = Key('closetCategoryDropdown');
  static const subcategoryKey = Key('closetSubcategoryDropdown');
  static const seasonKey = Key('closetSeasonDropdown');
  static const sortKey = Key('closetSortDropdown');

  static const List<String> _seasonOptions = [
    kClosetSeasonAll,
    ...AppConstants.seasons, // 春/夏/秋/冬/オールシーズン（既存のseason値を使用）
  ];

  @override
  Widget build(BuildContext context) {
    final subs = WardrobeTaxonomy.subcategoriesOf(selectedCategory);
    final showSub = selectedCategory != null && subs.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _categoryDropdown()),
              if (showSub) ...[
                const SizedBox(width: 12),
                Expanded(child: _subcategoryDropdown(subs)),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _seasonDropdown()),
              const SizedBox(width: 12),
              Expanded(child: _sortDropdown()),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _categoryDropdown() {
    return DropdownButtonFormField<String?>(
      key: categoryKey,
      initialValue: selectedCategory,
      isExpanded: true,
      decoration: _dec('カテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('すべて')),
        for (final c in WardrobeTaxonomy.categories)
          DropdownMenuItem<String?>(value: c.value, child: Text(c.label)),
      ],
      onChanged: onCategory,
    );
  }

  Widget _subcategoryDropdown(List<WardrobeSubcategoryOption> subs) {
    // 既存の未知サブカテゴリ値でもクラッシュしないよう候補に補う。
    final values = subs.map((s) => s.value).toList();
    final hasUnknown = selectedSubcategory != null &&
        !values.contains(selectedSubcategory);
    return DropdownButtonFormField<String?>(
      key: subcategoryKey,
      initialValue: selectedSubcategory,
      isExpanded: true,
      decoration: _dec('サブカテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('すべて')),
        for (final s in subs)
          DropdownMenuItem<String?>(value: s.value, child: Text(s.label)),
        if (hasUnknown)
          DropdownMenuItem<String?>(
              value: selectedSubcategory,
              child: Text('$selectedSubcategory')),
      ],
      onChanged: onSubcategory,
    );
  }

  Widget _seasonDropdown() {
    return DropdownButtonFormField<String>(
      key: seasonKey,
      initialValue: selectedSeason,
      isExpanded: true,
      decoration: _dec('シーズン'),
      items: [
        for (final s in _seasonOptions)
          DropdownMenuItem<String>(value: s, child: Text(s)),
      ],
      onChanged: (v) {
        if (v != null) onSeason(v);
      },
    );
  }

  Widget _sortDropdown() {
    return DropdownButtonFormField<ClosetSort>(
      key: sortKey,
      initialValue: selectedSort,
      isExpanded: true,
      decoration: _dec('並び替え'),
      items: [
        for (final s in ClosetSort.values)
          DropdownMenuItem<ClosetSort>(value: s, child: Text(s.label)),
      ],
      onChanged: (v) {
        if (v != null) onSort(v);
      },
    );
  }
}
