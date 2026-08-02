import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/models/wear_log.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';

/// Phase UI-5：着用記録まわりの共通表示部品。

/// 月ごとにまとめた着用記録（各月内は取得順＝新しい順を維持）。
typedef WearLogMonthGroup = ({int year, int month, List<WearLog> logs});

/// [logs] を月単位へまとめる。Repository の取得順（新しい順）は壊さない。
List<WearLogMonthGroup> groupWearLogsByMonth(List<WearLog> logs) {
  final groups = <String, List<WearLog>>{};
  final order = <String>[];
  for (final log in logs) {
    final key = '${log.wornDate.year}-${log.wornDate.month}';
    if (!groups.containsKey(key)) {
      groups[key] = [];
      order.add(key);
    }
    groups[key]!.add(log);
  }
  return [
    for (final key in order)
      (
        year: groups[key]!.first.wornDate.year,
        month: groups[key]!.first.wornDate.month,
        logs: groups[key]!,
      ),
  ];
}

/// 「最近着ていない」判定（既存 getUnderusedItems と同じ条件）。
bool isUnderusedItem(WardrobeItem item, {int days = 30, DateTime? now}) {
  if (item.wearCount == 0) return true;
  final last = item.lastWornDate;
  if (last == null) return false;
  final threshold = (now ?? DateTime.now()).subtract(Duration(days: days));
  return last.isBefore(threshold);
}

/// 記録一覧のカード（Phase UI-5 §8）。
class WearLogHistoryCard extends StatelessWidget {
  const WearLogHistoryCard({
    super.key,
    required this.log,
    required this.items,
    required this.onTap,
  });

  final WearLog log;

  /// 解決済み（現存する）アイテム。件数は log.itemIds と一致しないことがある。
  final List<WardrobeItem> items;
  final VoidCallback onTap;

  /// カード内に並べる画像の最大数。
  static const int maxThumbnails = 4;

  static const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  /// 月見出しがあるため、カード内では年を省略する。
  static String dayLabel(DateTime d) =>
      '${d.month}月${d.day}日（${_weekdays[d.weekday - 1]}）';

  @override
  Widget build(BuildContext context) {
    final count = log.itemIds.length;
    // 5点以上のときは3枚＋残数、4点以下はそのまま並べる。
    final overflowing = count > maxThumbnails;
    final shown =
        items.take(overflowing ? maxThumbnails - 1 : maxThumbnails).toList();
    final rest = overflowing ? count - shown.length : 0;
    final memo = log.memo;

    return Semantics(
      button: true,
      label: '${dayLabel(log.wornDate)}、$count点',
      child: AppCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    dayLabel(log.wornDate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ClosettaChip(label: '$count点'),
              ],
            ),
            if (log.outfitId != null) ...[
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: ClosettaChip(label: 'コーデから記録', icon: Icons.style),
              ),
            ],
            if (shown.isNotEmpty || rest > 0) ...[
              const SizedBox(height: 12),
              WearLogThumbnailRow(items: shown, extra: rest),
            ],
            if (memo != null && memo.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                memo,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: ClosettaBrand.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 記録カード内のサムネイル列（最大4枚＋残数）。
class WearLogThumbnailRow extends StatelessWidget {
  const WearLogThumbnailRow({
    super.key,
    required this.items,
    this.extra = 0,
    this.onTapItem,
  });

  final List<WardrobeItem> items;

  /// 表示しきれなかった件数（0なら出さない）。
  final int extra;
  final void Function(WardrobeItem item)? onTapItem;

  @override
  Widget build(BuildContext context) {
    const slots = WearLogHistoryCard.maxThumbnails;
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final tileWidth = (constraints.maxWidth - gap * (slots - 1)) / slots;
      final height = tileWidth / (4 / 5);
      return SizedBox(
        height: height,
        child: Row(
          children: [
            for (var i = 0; i < slots; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              Expanded(
                child: i < items.length
                    ? ClosettaItemThumbnail(
                        item: items[i],
                        radius: DesignTokens.chipRadius,
                        semanticLabel:
                            items[i].itemName ?? items[i].mainCategory,
                        onTap: onTapItem == null
                            ? null
                            : () => onTapItem!(items[i]),
                      )
                    // 残数タイルは末尾のスロットに置く。
                    : (extra > 0 && i == slots - 1)
                        ? _more(extra)
                        : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    });
  }

  Widget _more(int count) => DecoratedBox(
        decoration: BoxDecoration(
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
        ),
        child: Center(
          child: Text(
            '+$count',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ),
      );
}

/// 「最近着ていないアイテム」の横スクロール（Phase UI-5 §5）。
class UnderusedItemStrip extends StatelessWidget {
  const UnderusedItemStrip({
    super.key,
    required this.items,
    required this.onTapItem,
  });

  final List<WardrobeItem> items;
  final void Function(WardrobeItem item) onTapItem;

  static const int maxItems = 6;

  /// タイル幅（画像は 4:5）。
  static const double tileWidth = 96;

  /// フォント拡大に追従した高さ（溢れさせない）。
  static double stripHeight(TextScaler scaler) =>
      // 端数で 1px 溢れないよう少し余裕を持たせる。
      tileWidth / (4 / 5) +
      6 +
      scaler.scale(11) * 1.5 +
      scaler.scale(10) * 1.5 +
      2;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = items.take(maxItems).toList();
    final height = stripHeight(MediaQuery.textScalerOf(context));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '最近着ていないアイテム',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              SizedBox(height: 2),
              Text(
                '次のコーデに取り入れてみませんか？',
                style:
                    TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _tile(shown[i]),
          ),
        ),
      ],
    );
  }

  Widget _tile(WardrobeItem item) {
    final name = (item.itemName?.isNotEmpty == true)
        ? item.itemName!
        : item.mainCategory;
    final last = item.lastWornDate;
    return SizedBox(
      width: tileWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: tileWidth / (4 / 5),
            child: ClosettaItemThumbnail(
              item: item,
              radius: DesignTokens.chipRadius,
              semanticLabel: name,
              onTap: () => onTapItem(item),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          Text(
            last == null ? 'まだ記録なし' : '最終 ${AppDateUtils.md(last)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 10, height: 1.5, color: ClosettaBrand.textSecondary),
          ),
        ],
      ),
    );
  }
}
