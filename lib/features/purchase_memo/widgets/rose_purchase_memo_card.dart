import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import 'purchase_memo_image.dart';

/// 購入メモステータスのアイコン（文字と併用し、色だけに頼らない・UI-7C）。
IconData rosePurchaseMemoStatusIcon(String status) {
  switch (status) {
    case 'planned':
      return Icons.shopping_bag_outlined;
    case 'purchased':
      return Icons.check_circle_outline;
    case 'skipped':
      return Icons.do_not_disturb_on_outlined;
    case 'hold':
      return Icons.pause_circle_outline;
    default: // considering
      return Icons.lightbulb_outline;
  }
}

/// CLOSETTA Rose 専用の購入メモカード（Phase UI-7C）。
/// データ・操作（編集遷移/ステータス変更/削除/複数選択）は既存一覧と共有し、
/// 見た目だけを Rose（白カード・角丸・薄枠・弱い影・文字＋アイコンの状態表示）にする。
class RosePurchaseMemoCard extends ConsumerWidget {
  final PurchaseMemo memo;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<String> onStatusChange;
  final VoidCallback onDelete;
  final bool selectionMode;
  final bool selected;

  const RosePurchaseMemoCard({
    super.key,
    required this.memo,
    required this.onTap,
    this.onLongPress,
    required this.onStatusChange,
    required this.onDelete,
    this.selectionMode = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final m = memo;
    final statusLabel = PurchaseMemoStatus.labels[m.status] ?? m.status;
    final subLine = [m.brand, m.category, m.subCategory]
        .where((e) => e != null && e.isNotEmpty)
        .join(' / ');

    return Semantics(
      label: selected ? '選択中' : null,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? colors.selectedBackground : colors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 画像は比率統一（正方形）。無し/失敗時は既存プレースホルダー。
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: PurchaseMemoImage(memo: m, preferThumbnail: true),
                ),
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
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: colors.textMain)),
                        ),
                        if (m.expectedPrice != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(PriceUtils.yen(m.expectedPrice),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: colors.primaryDark)),
                          ),
                        ],
                      ],
                    ),
                    if (subLine.isNotEmpty)
                      Text(subLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: colors.textSubtle)),
                    if (m.memo != null && m.memo!.isNotEmpty)
                      Text(m.memo!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: colors.textSubtle)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        // ステータスは文字＋アイコンで表示（色だけに頼らない）
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: colors.surfaceSoft,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(rosePurchaseMemoStatusIcon(m.status),
                                    size: 13, color: colors.primaryDark),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(statusLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: colors.primaryDark)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                              'チェック ${m.checkedCount}/${PrePurchaseCheck.totalCount}',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11, color: colors.textSubtle)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              _trailing(colors.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _trailing(Color accent) {
    if (selectionMode) {
      return Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        color: selected ? accent : AppColors.textSub,
      );
    }
    // クイック操作は既存カードと同じ PopupMenu（ステータス変更＋削除）
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_horiz, color: AppColors.textSub),
      tooltip: 'ステータス変更・削除',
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
    );
  }
}
