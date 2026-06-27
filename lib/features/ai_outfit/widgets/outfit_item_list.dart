import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_bottom_navigation.dart' show ItemThumbnail;

/// AIコーデの使用アイテム一覧（登録済みのみ）
class OutfitItemList extends StatelessWidget {
  final List<({AiOutfitItem ai, WardrobeItem item})> resolved;
  const OutfitItemList({super.key, required this.resolved});

  @override
  Widget build(BuildContext context) {
    if (resolved.isEmpty) {
      return const Text('表示できる登録アイテムがありませんでした。',
          style: TextStyle(color: AppColors.textSub));
    }
    return Column(
      children: resolved.map((e) {
        final item = e.item;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: ItemThumbnail(
                    imageUrl: item.imageUrl, category: item.mainCategory),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${item.itemName ?? item.mainCategory}'
                        '${e.ai.role.isNotEmpty ? '（${e.ai.role}）' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (e.ai.reason.isNotEmpty)
                      Text(e.ai.reason,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textSub)),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
