import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/outfit.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../share_card/share_card_sheet.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';

/// OutfitDetailScreen：コーデの構成アイテムと操作（着用記録へ / 共有）
class OutfitDetailScreen extends ConsumerWidget {
  final Outfit outfit;
  const OutfitDetailScreen({super.key, required this.outfit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allItemsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(outfit.name ?? 'コーデ')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: Row(
          children: [
            Expanded(
              child: AppOutlinedButton(
                label: '共有',
                icon: Icons.ios_share,
                onPressed: () {
                  final all = ref.read(allItemsProvider).valueOrNull ??
                      const <WardrobeItem>[];
                  final byId = {for (final i in all) i.id: i};
                  final items = outfit.items
                      .map((oi) => byId[oi.wardrobeItemId])
                      .whereType<WardrobeItem>()
                      .toList();
                  showShareCardSheet(
                    context,
                    ref,
                    ShareCardPayload.fromOutfit(
                      title: outfit.name ?? 'コーデ',
                      items: items,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                label: '着用記録へ',
                icon: Icons.event_available_outlined,
                onPressed: () => context.push(RouteNames.wearLog, extra: {
                  'outfit_id': outfit.id,
                  'item_ids':
                      outfit.items.map((e) => e.wardrobeItemId).toList(),
                }),
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Row(
              children: [
                if (outfit.scene != null) _chip(outfit.scene!),
                if (outfit.aiGenerated) _chip('AI提案'),
                const Spacer(),
                if (outfit.score != null)
                  Text('スコア ${outfit.score}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark)),
              ],
            ),
          ),
          if (outfit.aiComment != null && outfit.aiComment!.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Text(outfit.aiComment!,
                  style: const TextStyle(height: 1.5)),
            ),
          ],
          const SizedBox(height: 12),
          const SectionTitle('使用アイテム'),
          itemsAsync.maybeWhen(
            data: (owned) {
              final map = {for (final i in owned) i.id: i};
              final used = outfit.items
                  .map((oi) => map[oi.wardrobeItemId])
                  .whereType<WardrobeItem>()
                  .toList();
              if (used.isEmpty) {
                return const Text('アイテム情報がありません',
                    style: TextStyle(color: AppColors.textSub));
              }
              return Column(
                children: used
                    .map((item) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 56,
                                height: 56,
                                child: WardrobeImage(
                                    item: item, preferThumbnail: true),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(item.itemName ?? item.mainCategory,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ))
                    .toList(),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Chip(label: Text(label)),
      );
}
