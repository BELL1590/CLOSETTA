import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../closet_filter_logic.dart';

/// 絞り込みシートの結果（サブカテゴリ・季節）。
typedef ClosetFilterSelection = ({String? subcategory, String season});

/// 絞り込みボトムシート（Phase UI-2 §7.1）。
///
/// 「この条件で表示」を押したときだけ反映する（閉じるだけでは変更しない）。
/// 戻り値 null は「変更なし」。
Future<ClosetFilterSelection?> showClosetFilterSheet(
  BuildContext context, {
  required String? category,
  required String? subcategory,
  required String season,
}) {
  return showModalBottomSheet<ClosetFilterSelection>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(DesignTokens.modalRadius),
      ),
    ),
    builder: (_) => _ClosetFilterSheet(
      category: category,
      subcategory: subcategory,
      season: season,
    ),
  );
}

class _ClosetFilterSheet extends StatefulWidget {
  const _ClosetFilterSheet({
    required this.category,
    required this.subcategory,
    required this.season,
  });

  final String? category;
  final String? subcategory;
  final String season;

  @override
  State<_ClosetFilterSheet> createState() => _ClosetFilterSheetState();
}

class _ClosetFilterSheetState extends State<_ClosetFilterSheet> {
  static const applyKey = Key('closetFilterApply');
  static const clearKey = Key('closetFilterClear');

  late String? _subcategory = widget.subcategory;
  late String _season = widget.season;

  static const List<String> _seasonOptions = [
    kClosetSeasonAll,
    ...AppConstants.seasons,
  ];

  @override
  Widget build(BuildContext context) {
    final subs = WardrobeTaxonomy.subcategoriesOf(widget.category);
    final hasUnknownSub =
        _subcategory != null && !subs.any((s) => s.value == _subcategory);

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
            // 小型端末では選択肢だけスクロールし、操作ボタンは常に見える。
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.category == null)
                      const Text(
                        'サブカテゴリはカテゴリを選ぶと絞り込めます',
                        style: TextStyle(
                            fontSize: 12, color: ClosettaBrand.textSecondary),
                      )
                    else ...[
                      const _SheetLabel('サブカテゴリ'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _option('すべて', _subcategory == null,
                              () => setState(() => _subcategory = null)),
                          for (final s in subs)
                            _option(s.label, _subcategory == s.value,
                                () => setState(() => _subcategory = s.value)),
                          // 既存の未知サブカテゴリ値でも選択状態を失わない。
                          if (hasUnknownSub)
                            _option(_subcategory!, true, () {}),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
                    const _SheetLabel('季節'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in _seasonOptions)
                          _option(s, _season == s,
                              () => setState(() => _season = s)),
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
                      onPressed: () => Navigator.of(context).pop(
                        (subcategory: null, season: kClosetSeasonAll),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ClosettaPrimaryButton(
                      key: applyKey,
                      label: 'この条件で表示',
                      onPressed: () => Navigator.of(context).pop(
                        (subcategory: _subcategory, season: _season),
                      ),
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

  Widget _option(String label, bool selected, VoidCallback onTap) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? ClosettaBrand.primary : ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : ClosettaBrand.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetLabel extends StatelessWidget {
  const _SheetLabel(this.text);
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

/// 並び替えシート（Phase UI-2 §7.2）。既存の [ClosetSort] のみを使う。
Future<ClosetSort?> showClosetSortSheet(
  BuildContext context, {
  required ClosetSort selected,
}) {
  return showModalBottomSheet<ClosetSort>(
    context: context,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(DesignTokens.modalRadius),
      ),
    ),
    builder: (sheetContext) => SafeArea(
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
          for (final s in ClosetSort.values)
            ListTile(
              key: Key('closetSortOption:${s.name}'),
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
  );
}
