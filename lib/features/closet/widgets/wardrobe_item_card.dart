import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/wardrobe_image.dart';

/// クローゼット一覧のアイテムカード
class WardrobeItemCard extends ConsumerWidget {
  final WardrobeItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final bool selected;

  const WardrobeItemCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                WardrobeImage(item: item, preferThumbnail: true),
                if (selected)
                  // 選択済み：枠線 + 薄いオーバーレイ
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: colors.selectedBorder, width: 3),
                      color: colors.selectedBackground.withValues(alpha: 0.65),
                    ),
                  ),
                if (selectionMode)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: _checkBadge(selected, colors.primary),
                  ),
              ],
            ),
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
                  style:
                      const TextStyle(color: AppColors.textSub, fontSize: 11),
                ),
              ),
            ],
          ),
          // v1では着用単価を一般ユーザーUIに表示しない（UI-7D 補正2）。着用回数のみ。
          Text(
            item.wearCount > 0 ? '着用${item.wearCount}回' : '未着用',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.primaryDark, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _checkBadge(bool selected, Color accent) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? accent : Colors.white70,
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      padding: const EdgeInsets.all(2),
      child: Icon(
        selected ? Icons.check : Icons.circle_outlined,
        size: 18,
        color: selected ? Colors.white : AppColors.textSub,
      ),
    );
  }
}
