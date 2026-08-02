import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/closetta_outfit_parts.dart';

/// AIコーデ結果カード（Phase UI-4 Part C）。
///
/// アイテム画像を主役に、タイトル・天気・コメントを整理する。
/// 表示するアイテムは既存の resolveOwnedItems で所有アイテムだけに絞る
/// （登録外 item_id は出さない）。score は主役にしないため表示しない。
class AiOutfitResultCard extends ConsumerWidget {
  final AiOutfitResult result;
  const AiOutfitResultCard({super.key, required this.result});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned =
        ref.watch(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final service = ref.read(aiOutfitServiceProvider);
    final resolved = service.resolveOwnedItems(result, owned);
    final items = resolved.map((e) => e.item).toList();
    final title =
        result.outfitTitle.trim().isEmpty ? '今日のコーデ' : result.outfitTitle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: ClosettaChip(label: 'AI提案', icon: Icons.auto_awesome),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.3,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              if (result.weatherSummary.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ClosettaWeatherChip(label: result.weatherSummary),
                ),
              ],
              const SizedBox(height: 14),
              if (items.isEmpty)
                const Text(
                  '表示できる登録アイテムがありませんでした。',
                  style: TextStyle(
                      fontSize: 12, color: ClosettaBrand.textSecondary),
                )
              else
                ClosettaOutfitItems(
                  items: items,
                  slots: items.length > 3 ? 3 : items.length,
                  onTapItem: (item) => openItemDetail(context, item),
                ),
            ],
          ),
        ),
        if (result.styleComment.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          ClosettaOutfitReasonCard(
            title: 'このコーデのポイント',
            body: result.styleComment,
            icon: Icons.favorite_outline,
          ),
        ],
        if (result.weatherPoint.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          ClosettaOutfitReasonCard(
            title: '天気のポイント',
            body: result.weatherPoint,
            icon: Icons.umbrella_outlined,
          ),
        ],
        if (result.caution.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          ClosettaOutfitReasonCard(
            title: 'ひとこと',
            body: result.caution,
            icon: Icons.info_outline,
          ),
        ],
      ],
    );
  }
}
