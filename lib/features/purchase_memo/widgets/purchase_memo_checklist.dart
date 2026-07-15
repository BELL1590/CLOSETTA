import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/models/purchase_memo.dart';

/// 買う前チェック（Phase 5.21）。買い物前チェックを購入予定メモ内の補助項目に統合。
/// 5項目のチェックリスト＋進捗＋簡易判定。state は呼び出し側が保持する。
class PurchaseMemoChecklist extends StatelessWidget {
  final Map<String, bool> values;
  final ValueChanged<Map<String, bool>> onChanged;

  const PurchaseMemoChecklist({
    super.key,
    required this.values,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final checked = PrePurchaseCheck.checkedCount(values);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('買う前チェック',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            Text('チェック $checked/${PrePurchaseCheck.totalCount}',
                style: const TextStyle(
                    color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 4),
        for (final item in PrePurchaseCheck.items)
          CheckboxListTile(
            value: values[item.$1] ?? false,
            onChanged: (v) {
              final next = Map<String, bool>.from(values);
              next[item.$1] = v ?? false;
              onChanged(next);
            },
            title: Text(item.$2, style: const TextStyle(fontSize: 13)),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
            visualDensity: VisualDensity.compact,
            activeColor: AppColors.primary,
          ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            PrePurchaseCheck.judgment(checked),
            style: const TextStyle(fontSize: 13, color: AppColors.textMain),
          ),
        ),
      ],
    );
  }
}
