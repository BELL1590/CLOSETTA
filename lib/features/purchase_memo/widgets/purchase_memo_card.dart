import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import 'purchase_memo_image.dart';

/// 購入予定メモ一覧カード（Phase 5.21 / 5.22 / 5.24.1）。
/// 画像サムネ + カテゴリ/サブカテゴリ + 主要情報 + 買う前チェック進捗。
/// 複数選択モードに対応（選択中はテーマカラーの淡い背景＋枠線＋チェック）。
class PurchaseMemoCard extends ConsumerWidget {
  final PurchaseMemo memo;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<String> onStatusChange;
  final VoidCallback onDelete;
  final bool selectionMode;
  final bool selected;

  const PurchaseMemoCard({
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
    final skin = ref.watch(designThemeProvider);
    final accent = colors.primary;
    final m = memo;
    final checked = m.checkedCount;

    // カテゴリ / サブカテゴリ を優先表示。無ければブランド/色をフォールバック。
    final catLine = [m.category, m.subCategory]
        .where((e) => e != null && e.isNotEmpty)
        .join(' / ');
    final fallback = [m.brand, m.color]
        .where((e) => e != null && e.isNotEmpty)
        .join(' / ');
    final sub = catLine.isNotEmpty ? catLine : fallback;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? colors.selectedBackground : colors.cardBackground,
          borderRadius: BorderRadius.circular(skin.cardRadius),
          border: Border.all(
            color: selected ? colors.selectedBorder : colors.border,
            width: selected ? 2 : skin.cardBorderWidth,
          ),
          boxShadow: skin.hasHardShadow
              ? [
                  BoxShadow(
                    color: colors.textMain.withValues(alpha: 0.16),
                    offset: const Offset(3, 3),
                    blurRadius: 0,
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                  // 狭幅・文字拡大でも overflow しないよう、バッジ側を
                  // Flexible にして省略する（通常幅の見た目は不変・UI-8）。
                  Row(
                    children: [
                      Flexible(
                          child: _badge(
                              PurchaseMemoStatus.labels[m.status] ?? m.status)),
                      if (m.priority != null &&
                          PurchaseMemoPriority.labels
                              .containsKey(m.priority)) ...[
                        const SizedBox(width: 6),
                        Flexible(
                            child: _badge(
                                '優先度 ${PurchaseMemoPriority.labels[m.priority]}')),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                            'チェック $checked/${PrePurchaseCheck.totalCount}',
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.textSub)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            _trailing(accent),
          ],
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
    return PopupMenuButton<String>(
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.primaryDark)),
    );
  }
}
