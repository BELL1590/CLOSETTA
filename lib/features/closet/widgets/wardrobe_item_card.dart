import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_bottom_navigation.dart' show ItemThumbnail;

/// クローゼット一覧のアイテムカード
class WardrobeItemCard extends StatelessWidget {
  final WardrobeItem item;
  final VoidCallback onTap;
  const WardrobeItemCard({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ItemThumbnail(
                imageUrl: item.imageUrl, category: item.mainCategory),
          ),
          const SizedBox(height: 6),
          Text(item.itemName ?? item.mainCategory,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          Row(
            children: [
              Expanded(
                child: Text(
                  [item.color, item.mainCategory]
                      .where((e) => e != null && e.isNotEmpty)
                      .join(' / '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textSub, fontSize: 11),
                ),
              ),
            ],
          ),
          Text(
            item.wearCount > 0
                ? '着用${item.wearCount}回・${item.costPerWearLabel}'
                : '未着用',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.primaryDark, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
