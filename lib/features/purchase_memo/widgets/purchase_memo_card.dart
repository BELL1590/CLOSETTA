import 'package:flutter/material.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart';
import 'purchase_memo_image.dart';

/// 購入予定メモの一覧カード（Phase UI-6 §11）。
///
/// 画像を主役に、名前・価格・カテゴリ・ステータス・優先度・チェック進捗を並べる。
/// 複数選択は廃止したため、選択状態のAPIは持たない。
class PurchaseMemoCard extends StatelessWidget {
  final PurchaseMemo memo;
  final VoidCallback onTap;
  final ValueChanged<String> onStatusChange;
  final VoidCallback onDelete;

  /// ステータス更新・削除の進行中（メニューを無効化する）。
  final bool busy;

  const PurchaseMemoCard({
    super.key,
    required this.memo,
    required this.onTap,
    required this.onStatusChange,
    required this.onDelete,
    this.busy = false,
  });

  static const menuKey = Key('purchaseMemoCardMenu');
  static const deleteValue = '__delete__';

  @override
  Widget build(BuildContext context) {
    final m = memo;
    final checked = m.checkedCount;
    final name = m.itemName ?? '名称未設定';
    final statusLabel = PurchaseMemoStatus.labels[m.status] ?? m.status;

    // カテゴリ / サブカテゴリ を優先。無ければブランド/色をフォールバック。
    final catLine = [m.category, m.subCategory]
        .where((e) => e != null && e.isNotEmpty)
        .join(' / ');
    final fallback =
        [m.brand, m.color].where((e) => e != null && e.isNotEmpty).join(' / ');
    final sub = catLine.isNotEmpty ? catLine : fallback;

    return Semantics(
      button: true,
      label: [
        name,
        if (m.expectedPrice != null) PriceUtils.yen(m.expectedPrice),
        statusLabel,
      ].join('、'),
      child: AppCard(
        onTap: busy ? null : onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 80,
              height: 80 / (4 / 5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
                child: ColoredBox(
                  color: ClosettaBrand.secondarySurface,
                  child: PurchaseMemoImage(memo: m, preferThumbnail: true),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  if (m.expectedPrice != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      PriceUtils.yen(m.expectedPrice),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: ClosettaBrand.primary,
                      ),
                    ),
                  ],
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, color: ClosettaBrand.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ClosettaChip(label: statusLabel),
                      if (m.priority != null &&
                          PurchaseMemoPriority.labels.containsKey(m.priority))
                        ClosettaChip(
                          label:
                              '優先度 ${PurchaseMemoPriority.labels[m.priority]}',
                          backgroundColor: ClosettaBrand.secondarySurface,
                          foregroundColor: ClosettaBrand.textSecondary,
                        ),
                      Text(
                        'チェック $checked/${PrePurchaseCheck.totalCount}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: ClosettaBrand.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            _menu(),
          ],
        ),
      ),
    );
  }

  /// 三点メニュー（ステータス変更・削除）。タップ領域は44px以上。
  Widget _menu() {
    return Semantics(
      button: true,
      label: 'その他の操作',
      child: PopupMenuButton<String>(
        key: menuKey,
        enabled: !busy,
        tooltip: 'その他の操作',
        icon: const Icon(Icons.more_horiz, color: ClosettaBrand.textSecondary),
        constraints: const BoxConstraints(minWidth: 44),
        onSelected: (v) {
          if (v == deleteValue) {
            onDelete();
            return;
          }
          // 同じステータスへの無駄な更新は行わない。
          if (v == memo.status) return;
          onStatusChange(v);
        },
        itemBuilder: (_) => [
          for (final e in PurchaseMemoStatus.labels.entries)
            PopupMenuItem(
              value: e.key,
              enabled: e.key != memo.status,
              child: Row(
                children: [
                  Expanded(child: Text('「${e.value}」に変更')),
                  if (e.key == memo.status)
                    const Icon(Icons.check,
                        size: 16, color: ClosettaBrand.primary),
                ],
              ),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: deleteValue,
            child: Text('削除',
                style: TextStyle(color: ClosettaDangerButton.danger)),
          ),
        ],
      ),
    );
  }
}
