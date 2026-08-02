import 'package:flutter/material.dart';

import '../../../data/models/purchase_memo.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../purchase_memo_filter_logic.dart';

/// 絞り込みシートの結果（カテゴリ・サブカテゴリ・優先度・チェック状態）。
typedef PurchaseMemoFilterSelection = ({
  String? category,
  String? subcategory,
  String? priority,
  PurchaseMemoCheckFilter check,
});

/// 購入予定メモの絞り込みボトムシート（Phase UI-6 §9.1）。
///
/// 「この条件で表示」を押したときだけ反映する（閉じるだけでは変更しない）。
Future<PurchaseMemoFilterSelection?> showPurchaseMemoFilterSheet(
  BuildContext context, {
  required String? category,
  required String? subcategory,
  required String? priority,
  required PurchaseMemoCheckFilter check,
}) {
  return showModalBottomSheet<PurchaseMemoFilterSelection>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
    ),
    builder: (_) => _PurchaseMemoFilterSheet(
      category: category,
      subcategory: subcategory,
      priority: priority,
      check: check,
    ),
  );
}

class _PurchaseMemoFilterSheet extends StatefulWidget {
  const _PurchaseMemoFilterSheet({
    required this.category,
    required this.subcategory,
    required this.priority,
    required this.check,
  });

  final String? category;
  final String? subcategory;
  final String? priority;
  final PurchaseMemoCheckFilter check;

  @override
  State<_PurchaseMemoFilterSheet> createState() =>
      _PurchaseMemoFilterSheetState();
}

class _PurchaseMemoFilterSheetState extends State<_PurchaseMemoFilterSheet> {
  static const applyKey = Key('purchaseMemoFilterApply');
  static const clearKey = Key('purchaseMemoFilterClear');

  late String? _category = widget.category;
  late String? _subcategory = widget.subcategory;
  late String? _priority = widget.priority;
  late PurchaseMemoCheckFilter _check = widget.check;

  @override
  Widget build(BuildContext context) {
    final subs = WardrobeTaxonomy.subcategoriesOf(_category);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Text(
                '絞り込み',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Label('カテゴリ'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ClosettaOptionChip(
                          label: 'すべて',
                          selected: _category == null,
                          onTap: () => setState(() {
                            _category = null;
                            _subcategory = null;
                          }),
                        ),
                        for (final c in WardrobeTaxonomy.categories)
                          ClosettaOptionChip(
                            label: c.label,
                            selected: _category == c.value,
                            onTap: () => setState(() {
                              _category = c.value;
                              // カテゴリ変更でサブカテゴリをリセットする。
                              _subcategory = null;
                            }),
                          ),
                      ],
                    ),
                    if (_category != null && subs.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const _Label('サブカテゴリ'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ClosettaOptionChip(
                            label: 'すべて',
                            selected: _subcategory == null,
                            onTap: () => setState(() => _subcategory = null),
                          ),
                          for (final s in subs)
                            ClosettaOptionChip(
                              label: s.label,
                              selected: _subcategory == s.value,
                              onTap: () =>
                                  setState(() => _subcategory = s.value),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    const _Label('優先度'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ClosettaOptionChip(
                          label: 'すべて',
                          selected: _priority == null,
                          onTap: () => setState(() => _priority = null),
                        ),
                        for (final e in PurchaseMemoPriority.labels.entries)
                          ClosettaOptionChip(
                            label: e.value,
                            selected: _priority == e.key,
                            onTap: () => setState(() => _priority = e.key),
                          ),
                        ClosettaOptionChip(
                          label: '未設定',
                          selected: _priority == kMemoPriorityUnset,
                          onTap: () =>
                              setState(() => _priority = kMemoPriorityUnset),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const _Label('買う前チェック'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final f in PurchaseMemoCheckFilter.values)
                          ClosettaOptionChip(
                            label: f.label,
                            selected: _check == f,
                            onTap: () => setState(() => _check = f),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: ClosettaSecondaryButton(
                      key: clearKey,
                      label: '条件をクリア',
                      onPressed: () => Navigator.of(context).pop((
                        category: null,
                        subcategory: null,
                        priority: null,
                        check: PurchaseMemoCheckFilter.all,
                      )),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ClosettaPrimaryButton(
                      key: applyKey,
                      label: 'この条件で表示',
                      onPressed: () => Navigator.of(context).pop((
                        category: _category,
                        subcategory: _subcategory,
                        priority: _priority,
                        check: _check,
                      )),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: ClosettaBrand.textPrimary,
        ),
      );
}

/// 並び替えシート（Phase UI-6 §9.2）。既存の [PurchaseMemoSort] のみを使う。
Future<PurchaseMemoSort?> showPurchaseMemoSortSheet(
  BuildContext context, {
  required PurchaseMemoSort selected,
}) {
  return showModalBottomSheet<PurchaseMemoSort>(
    context: context,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '並び替え',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
              ),
            ),
            for (final s in PurchaseMemoSort.values)
              ListTile(
                key: Key('purchaseMemoSortOption:${s.name}'),
                title: Text(s.label),
                trailing: s == selected
                    ? const Icon(Icons.check, color: ClosettaBrand.primary)
                    : null,
                selected: s == selected,
                selectedColor: ClosettaBrand.primary,
                onTap: () => Navigator.of(sheetContext).pop(s),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
