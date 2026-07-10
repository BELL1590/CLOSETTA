import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../shared/widgets/wardrobe_image.dart';

/// 共有カードの中身（PNG化対象・Phase 5.36）。
///
/// - 実データ（アイテム画像・名前・カテゴリ・色/季節/シーン・trend_tags）を描画
/// - 1:1 正方形・淡色背景（SNS共有向け）
/// - trend_tags は最大3件。空なら行ごと非表示
/// - 画像がなくても placeholder で生成できる（クラッシュさせない）
/// - ブランド名・購入誘導は出さない（v1禁止事項）
class ShareCardContent extends ConsumerWidget {
  final ShareCardPayload payload;
  const ShareCardContent({super.key, required this.payload});

  static const _bg = AppColors.surface;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trend = payload.displayTrendTags;
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        color: _bg,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _brandRow(),
            const SizedBox(height: 12),
            Expanded(child: _imageArea()),
            const SizedBox(height: 14),
            Text(
              payload.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textMain,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            if (payload.subtitle != null && payload.subtitle!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                payload.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textSub, fontSize: 13),
              ),
            ],
            ..._details(),
            if (trend.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'トレンド: ${trend.join(' / ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primaryDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 10),
            _watermark(),
          ],
        ),
      ),
    );
  }

  Widget _brandRow() {
    final label = switch (payload.type) {
      ShareCardType.item => 'MY ITEM',
      ShareCardType.wearLog => "TODAY'S OUTFIT",
      ShareCardType.outfit => 'OUTFIT',
    };
    return Row(
      children: [
        const Text(
          'CLOSETTA',
          style: TextStyle(
            color: AppColors.primaryDark,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
            fontSize: 16,
          ),
        ),
        const Spacer(),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSub,
            fontSize: 11,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }

  Widget _imageArea() {
    final item = payload.item;
    if (item != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: WardrobeImage(item: item, radius: 18),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: const Center(
        child: Icon(Icons.checkroom, size: 56, color: AppColors.accent),
      ),
    );
  }

  /// 種類別の補足行（着用記録は日付/アイテム名/天気/メモ、アイテムは色/季節/シーン）。
  List<Widget> _details() {
    final rows = <Widget>[];
    if (payload.type == ShareCardType.item) {
      final metas = <String>[
        if (payload.colors.isNotEmpty) '色: ${payload.colors.join('・')}',
        if (payload.seasons.isNotEmpty) '季節: ${payload.seasons.join('・')}',
        if (payload.scenes.isNotEmpty) 'シーン: ${payload.scenes.join('・')}',
      ];
      for (final m in metas) {
        rows.add(_metaLine(m));
      }
    } else {
      if (payload.itemNames.isNotEmpty) {
        rows.add(_metaLine('アイテム: ${payload.itemNames.join(' / ')}'));
      }
      if (payload.weatherLabel != null && payload.weatherLabel!.isNotEmpty) {
        rows.add(_metaLine('天気: ${payload.weatherLabel}'));
      }
      if (payload.memo != null && payload.memo!.trim().isNotEmpty) {
        rows.add(_metaLine('メモ: ${payload.memo!.trim()}'));
      }
    }
    return rows;
  }

  Widget _metaLine(String text) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.textSub, fontSize: 12),
        ),
      );

  Widget _watermark() => Row(
        children: [
          const Icon(Icons.checkroom_outlined,
              size: 14, color: AppColors.textSub),
          const SizedBox(width: 4),
          Text(
            'CLOSETTA でクローゼット管理',
            style: TextStyle(
              color: AppColors.textSub.withValues(alpha: 0.8),
              fontSize: 11,
            ),
          ),
        ],
      );
}
