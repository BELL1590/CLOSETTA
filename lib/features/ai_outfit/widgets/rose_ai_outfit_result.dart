import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/share_card_payload.dart' show sortShareCardItemsForGrid;
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/wardrobe_image.dart';

/// CLOSETTA Rose 専用の AIコーデ結果ビュー（Phase UI-5）。
/// 生成・クレジット・所有アイテム検証・保存・共有は既存ロジックを共有し、
/// 表示のみを担当する（AIで着用画像は生成しない。登録済み画像を配置する）。
class RoseAiOutfitResultView extends ConsumerWidget {
  final AiOutfitResult result;
  final String scene;
  const RoseAiOutfitResultView(
      {super.key, required this.result, required this.scene});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final service = ref.read(aiOutfitServiceProvider);
    final owned = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    // 登録済み（所有）アイテムのみ解決（既存検証を再利用・登録外/削除済み除外）
    final resolved = service.resolveOwnedItems(result, owned);
    final items = sortShareCardItemsForGrid(
        resolved.map((e) => e.item).toList());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        // 1. 今日の条件サマリー（既存データのみ・未取得は固定値で補わない）
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surfaceSoft,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Icon(Icons.wb_cloudy_outlined,
                  size: 20, color: colors.primaryDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  result.weatherSummary.isNotEmpty
                      ? result.weatherSummary
                      : '天気情報なし',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.textMain),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.selectedBackground,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(scene,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.primaryDark)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (resolved.isEmpty)
          // 有効アイテム0件（登録外・削除済みのみ）でも安全に表示
          AppCard(
            child: Column(
              children: [
                Icon(Icons.error_outline, color: colors.textSubtle),
                const SizedBox(height: 8),
                const Text('提案に使用したアイテムを確認できませんでした',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Text('もう一度生成してください',
                    style:
                        TextStyle(fontSize: 12, color: colors.textSubtle)),
              ],
            ),
          )
        else ...[
          // 2. タイトル + メインコーデビジュアル（登録済み画像のみ）
          Text(result.outfitTitle,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
          const SizedBox(height: 10),
          _canvas(context, colors, items),
          const SizedBox(height: 16),

          // 3. 使用アイテム一覧（タップで既存アイテム詳細へ）
          Text('使用アイテム',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (var i = 0; i < resolved.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _itemRow(context, colors, resolved[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 4. AI提案理由（既存フィールドのみ）
          if (result.weatherPoint.isNotEmpty ||
              result.styleComment.isNotEmpty) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_outline,
                          size: 18, color: colors.primaryDark),
                      const SizedBox(width: 6),
                      Text('このコーデのポイント',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: colors.textMain)),
                    ],
                  ),
                  if (result.weatherPoint.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(result.weatherPoint,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.6,
                            color: colors.textMain)),
                  ],
                  if (result.styleComment.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(result.styleComment,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.6,
                            color: colors.textMain)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 5. 注意・補足（空なら非表示）
          if (result.caution.isNotEmpty) ...[
            AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline,
                      size: 18, color: colors.primaryDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(result.caution,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: colors.textMain)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],

        // 6. クレジット残高（loading/error は -- ・例外を伝播させない）
        _creditStatus(ref, colors),
      ],
    );
  }

  /// メインビジュアル：カテゴリ順に大2枚＋小最大4枚を配置（AI画像生成なし）。
  Widget _canvas(
      BuildContext context, dynamic colors, List<WardrobeItem> items) {
    final big = items.take(2).toList();
    final small = items.skip(2).take(4).toList();
    Widget tile(WardrobeItem item, {required double height}) {
      final name = item.itemName ?? item.mainCategory;
      return Expanded(
        child: Semantics(
          label: '$name（${item.mainCategory}）',
          button: true,
          child: GestureDetector(
            onTap: () =>
                context.push(RouteNames.itemDetail, extra: item.id),
            child: Container(
              height: height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surfaceSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.border),
              ),
              child: WardrobeImage(item: item, radius: 0),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < big.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                tile(big[i], height: 180),
              ],
            ],
          ),
          if (small.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < small.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  tile(small[i], height: 84),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemRow(BuildContext context, dynamic colors,
      ({AiOutfitItem ai, WardrobeItem item}) e) {
    final item = e.item;
    final name = item.itemName ?? item.mainCategory;
    return Semantics(
      label: '$name（${item.mainCategory}）',
      button: true,
      child: InkWell(
        onTap: () => context.push(RouteNames.itemDetail, extra: item.id),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              height: 52,
              child: WardrobeImage(item: item, preferThumbnail: true),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(
                    [
                      item.mainCategory,
                      if (item.brand != null && item.brand!.isNotEmpty)
                        item.brand!,
                    ].join(' / '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 11.5, color: colors.textSubtle),
                  ),
                  if (e.ai.reason.isNotEmpty)
                    Text(e.ai.reason,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: colors.textSubtle)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.textSubtle),
          ],
        ),
      ),
    );
  }

  Widget _creditStatus(WidgetRef ref, dynamic colors) {
    final creditAsync = ref.watch(creditBalanceProvider);
    final label = creditAsync.maybeWhen(
      data: (c) => 'AI残り ${c.total}回',
      orElse: () => 'AI残り --',
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.auto_awesome, size: 13, color: colors.textSubtle),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(fontSize: 12, color: colors.textSubtle)),
        ],
      ),
    );
  }
}
