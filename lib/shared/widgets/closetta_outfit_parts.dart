import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/route_names.dart';
import '../../core/theme/closetta_brand.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/wardrobe_item.dart';
import 'app_card.dart';
import 'closetta_components.dart';

/// Phase UI-4：コーデ表示の共通部品（表示専用・ロジックは画面側で持つ）。

/// コーデのアイテムを画像主役で並べる（最大 [slots] 点・4:5）。
///
/// [items] が足りない場合も枠は崩さず、プレースホルダーで埋める。
/// [onTapItem] を渡すとアイテム詳細へ遷移できる。
class ClosettaOutfitItems extends StatelessWidget {
  const ClosettaOutfitItems({
    super.key,
    required this.items,
    this.slots = 3,
    this.showLabels = true,
    this.onTapItem,
  });

  final List<WardrobeItem> items;
  final int slots;
  final bool showLabels;
  final void Function(WardrobeItem item)? onTapItem;

  @override
  Widget build(BuildContext context) {
    final count = slots;
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final tileWidth = (constraints.maxWidth - gap * (count - 1)) / count;
      final imageHeight = tileWidth / (4 / 5);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: gap),
            Expanded(
              child: _tile(i < items.length ? items[i] : null, imageHeight),
            ),
          ],
        ],
      );
    });
  }

  Widget _tile(WardrobeItem? item, double imageHeight) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: imageHeight,
          child: ClosettaItemThumbnail(
            item: item,
            radius: DesignTokens.chipRadius,
            semanticLabel: item?.itemName ?? item?.mainCategory ?? 'アイテム未選択',
            onTap: (item == null || onTapItem == null)
                ? null
                : () => onTapItem!(item),
          ),
        ),
        if (showLabels) ...[
          const SizedBox(height: 6),
          Text(
            item == null
                ? '—'
                : (item.itemName?.isNotEmpty == true
                    ? item.itemName!
                    : item.mainCategory),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          Text(
            item?.mainCategory ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 10, color: ClosettaBrand.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// 見出し付きの説明カード（本文が空なら何も出さない）。
class ClosettaOutfitReasonCard extends StatelessWidget {
  const ClosettaOutfitReasonCard({
    super.key,
    required this.title,
    required this.body,
    this.icon,
  });

  final String title;
  final String body;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (body.trim().isEmpty) return const SizedBox.shrink();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: ClosettaBrand.primary),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// アイテム詳細へ遷移するデフォルトのハンドラ（画面側で差し替え可）。
void openItemDetail(BuildContext context, WardrobeItem item) =>
    context.push(RouteNames.itemDetail, extra: item.id);

/// コーデの構成アイテムを ID から解決する（削除済みは安全に除外）。
List<WardrobeItem> resolveOutfitItems(
  List<String> itemIds,
  List<WardrobeItem> owned,
) {
  final byId = {for (final i in owned) i.id: i};
  return itemIds.map((id) => byId[id]).whereType<WardrobeItem>().toList();
}
