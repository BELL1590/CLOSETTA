import 'package:flutter/material.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/widgets/app_card.dart';
import 'purchase_memo_image.dart';

/// 購入予定メモ一覧カード（Phase 5.21）。画像サムネ + 主要情報 + 買う前チェック進捗。
class PurchaseMemoCard extends StatelessWidget {
  final PurchaseMemo memo;
  final VoidCallback onTap;
  final ValueChanged<String> onStatusChange;
  final VoidCallback onDelete;

  const PurchaseMemoCard({
    super.key,
    required this.memo,
    required this.onTap,
    required this.onStatusChange,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final m = memo;
    final checked = m.checkedCount;
    final sub = [
      if (m.brand != null && m.brand!.isNotEmpty) m.brand,
      if (m.category != null && m.category!.isNotEmpty) m.category,
      if (m.color != null && m.color!.isNotEmpty) m.color,
    ].whereType<String>().join(' / ');

    return AppCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 画像サムネ（無ければプレースホルダー）
          SizedBox(
            width: 64,
            height: 64,
            child: PurchaseMemoImage(memo: m, preferThumbnail: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(m.itemName ?? '名称未設定',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                    if (m.expectedPrice != null)
                      Text(PriceUtils.yen(m.expectedPrice),
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark)),
                  ],
                ),
                if (sub.isNotEmpty)
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSub, fontSize: 12)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _badge(PurchaseMemoStatus.labels[m.status] ?? m.status),
                    if (m.priority != null &&
                        PurchaseMemoPriority.labels.containsKey(m.priority)) ...[
                      const SizedBox(width: 6),
                      _badge('優先度 ${PurchaseMemoPriority.labels[m.priority]}'),
                    ],
                    const Spacer(),
                    Text('チェック $checked/${PrePurchaseCheck.totalCount}',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSub)),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz, color: AppColors.textSub),
            onSelected: (v) {
              if (v == '__delete__') {
                onDelete();
              } else {
                onStatusChange(v);
              }
            },
            itemBuilder: (_) => [
              for (final e in PurchaseMemoStatus.labels.entries)
                PopupMenuItem(value: e.key, child: Text('「${e.value}」に変更')),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: '__delete__',
                child: Text('削除', style: TextStyle(color: AppColors.warning)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _badge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(text,
          style: const TextStyle(fontSize: 11, color: AppColors.primaryDark)),
    );
  }
}
