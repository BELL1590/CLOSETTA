import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../shared/widgets/app_card.dart';
import 'outfit_item_list.dart';

/// AIコーデ結果カード（コーデ名・使用アイテム・天気ポイント・理由・注意点・スコア）
class AiOutfitResultCard extends ConsumerWidget {
  final AiOutfitResult result;
  const AiOutfitResultCard({super.key, required this.result});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allItemsProvider);
    final service = ref.read(aiOutfitServiceProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(result.outfitTitle,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('スコア ${result.score}',
                        style: const TextStyle(
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                            fontSize: 12)),
                  ),
                ],
              ),
              if (result.weatherSummary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(result.weatherSummary,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub)),
              ],
              const SizedBox(height: 12),
              itemsAsync.maybeWhen(
                data: (owned) => OutfitItemList(
                    resolved: service.resolveOwnedItems(result, owned)),
                orElse: () => const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (result.weatherPoint.isNotEmpty)
          _note(Icons.umbrella_outlined, '天気ポイント', result.weatherPoint),
        if (result.styleComment.isNotEmpty)
          _note(Icons.favorite_outline, 'スタイルコメント', result.styleComment),
        if (result.caution.isNotEmpty)
          _note(Icons.info_outline, '注意点', result.caution),
      ],
    );
  }

  Widget _note(IconData icon, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.primaryDark),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(body,
                      style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: AppColors.textMain)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
