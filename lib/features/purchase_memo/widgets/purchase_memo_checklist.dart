import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/purchase_memo.dart';

/// 買う前チェック（Phase UI-6 §18）。
///
/// 5項目のチェックリスト＋進捗＋簡易判定。state は呼び出し側が保持する。
/// 判定文言・判定ロジック（[PrePurchaseCheck]）は変更しない。
class PurchaseMemoChecklist extends StatelessWidget {
  final Map<String, bool> values;
  final ValueChanged<Map<String, bool>> onChanged;

  /// 保存中などで操作を止めたいとき。
  final bool enabled;

  const PurchaseMemoChecklist({
    super.key,
    required this.values,
    required this.onChanged,
    this.enabled = true,
  });

  static Key itemKey(String id) => Key('purchaseMemoCheck:$id');

  @override
  Widget build(BuildContext context) {
    final checked = PrePurchaseCheck.checkedCount(values);
    const total = PrePurchaseCheck.totalCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '買う前チェック',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$checked / $total',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: ClosettaBrand.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : checked / total,
            minHeight: 6,
            backgroundColor: ClosettaBrand.secondarySurface,
            valueColor:
                const AlwaysStoppedAnimation<Color>(ClosettaBrand.primary),
          ),
        ),
        const SizedBox(height: 8),
        for (final item in PrePurchaseCheck.items) _row(item.$1, item.$2),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ClosettaBrand.primarySoft,
            borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
          ),
          child: Text(
            PrePurchaseCheck.judgment(checked),
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  /// 1項目ずつの大きなチェック行（タップ領域48px以上）。
  Widget _row(String id, String label) {
    final selected = values[id] ?? false;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: itemKey(id),
          onTap: enabled
              ? () {
                  final next = Map<String, bool>.from(values);
                  next[id] = !selected;
                  onChanged(next);
                }
              : null,
          borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 22,
                  color:
                      selected ? ClosettaBrand.primary : ClosettaBrand.disabled,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
