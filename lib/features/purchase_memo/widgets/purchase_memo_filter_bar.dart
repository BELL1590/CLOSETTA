import 'package:flutter/material.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../purchase_memo_filter_logic.dart';
import 'purchase_memo_sort_dropdown.dart';

/// 購入予定メモのフィルター（Phase 5.23）。
/// 横スライドをやめ、Dropdown を2列グリッド風に配置：
///   ステータス  カテゴリ
///   サブカテゴリ 優先度
///   チェック    並び替え
/// サブカテゴリはカテゴリが「すべて」のとき非表示。
class PurchaseMemoFilterBar extends StatelessWidget {
  final String? status; // null = すべて
  final String? category; // null = すべて
  final String? subcategory; // null = すべて
  final String? priority; // null=すべて / kMemoPriorityUnset=未設定 / low/mid/high
  final PurchaseMemoCheckFilter check;
  final PurchaseMemoSort sort;
  final ValueChanged<String?> onStatus;
  final ValueChanged<String?> onCategory;
  final ValueChanged<String?> onSubcategory;
  final ValueChanged<String?> onPriority;
  final ValueChanged<PurchaseMemoCheckFilter> onCheck;
  final ValueChanged<PurchaseMemoSort> onSort;

  /// Rose ではステータスを横チップで出すため、ここでは非表示にできる（UI-7C）。
  final bool showStatus;

  const PurchaseMemoFilterBar({
    super.key,
    this.showStatus = true,
    required this.status,
    required this.category,
    required this.subcategory,
    required this.priority,
    required this.check,
    required this.sort,
    required this.onStatus,
    required this.onCategory,
    required this.onSubcategory,
    required this.onPriority,
    required this.onCheck,
    required this.onSort,
  });

  static const statusKey = Key('memoStatusDropdown');
  static const categoryKey = Key('memoCategoryFilterDropdown');
  static const subcategoryKey = Key('memoSubcategoryFilterDropdown');
  static const priorityKey = Key('memoPriorityDropdown');
  static const checkKey = Key('memoCheckDropdown');

  @override
  Widget build(BuildContext context) {
    final subs = WardrobeTaxonomy.subcategoriesOf(category);
    final showSub = category != null && subs.isNotEmpty;

    final cells = <Widget>[
      if (showStatus) _statusDropdown(),
      _categoryDropdown(),
      if (showSub) _subcategoryDropdown(subs),
      _priorityDropdown(),
      _checkDropdown(),
      PurchaseMemoSortDropdown(value: sort, onChanged: onSort),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        children: [
          for (var i = 0; i < cells.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cells[i]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: (i + 1 < cells.length)
                        ? cells[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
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
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _statusDropdown() {
    return DropdownButtonFormField<String?>(
      key: statusKey,
      initialValue: status,
      isExpanded: true,
      decoration: _dec('ステータス'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('すべて')),
        for (final e in PurchaseMemoStatus.labels.entries)
          DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
      ],
      onChanged: onStatus,
    );
  }

  Widget _categoryDropdown() {
    return DropdownButtonFormField<String?>(
      key: categoryKey,
      initialValue: category,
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
    final values = subs.map((s) => s.value).toList();
    final hasUnknown =
        subcategory != null && !values.contains(subcategory);
    return DropdownButtonFormField<String?>(
      key: subcategoryKey,
      initialValue: subcategory,
      isExpanded: true,
      decoration: _dec('サブカテゴリ'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('すべて')),
        for (final s in subs)
          DropdownMenuItem<String?>(value: s.value, child: Text(s.label)),
        if (hasUnknown)
          DropdownMenuItem<String?>(
              value: subcategory, child: Text('$subcategory')),
      ],
      onChanged: onSubcategory,
    );
  }

  Widget _priorityDropdown() {
    return DropdownButtonFormField<String?>(
      key: priorityKey,
      initialValue: priority,
      isExpanded: true,
      decoration: _dec('優先度'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('すべて')),
        for (final e in PurchaseMemoPriority.labels.entries)
          DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
        const DropdownMenuItem<String?>(
            value: kMemoPriorityUnset, child: Text('未設定')),
      ],
      onChanged: onPriority,
    );
  }

  Widget _checkDropdown() {
    return DropdownButtonFormField<PurchaseMemoCheckFilter>(
      key: checkKey,
      initialValue: check,
      isExpanded: true,
      decoration: _dec('チェック'),
      items: [
        for (final c in PurchaseMemoCheckFilter.values)
          DropdownMenuItem(value: c, child: Text(c.label)),
      ],
      onChanged: (v) {
        if (v != null) onCheck(v);
      },
    );
  }
}
