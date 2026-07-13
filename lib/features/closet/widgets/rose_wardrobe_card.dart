import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/wardrobe_image.dart';

/// CLOSETTA Rose 用のアイテムカード（Phase UI-3）。
/// 画像（上側角丸）＋カテゴリチップ＋名前＋ブランド＋着用情報。
/// 選択中は primary 枠＋右上チェック（色だけで表現しない）。
class RoseWardrobeCard extends ConsumerWidget {
  final WardrobeItem item;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const RoseWardrobeCard({
    super.key,
    required this.item,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final name = item.itemName ?? item.mainCategory;
    final wearLabel = item.lastWornDate != null
        ? '最終着用 ${item.lastWornDate!.month}/${item.lastWornDate!.day}'
        : (item.wearCount > 0 ? '着用${item.wearCount}回' : '未着用');

    return Semantics(
      label: selected ? '$name 選択中' : name,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: selected
                ? colors.selectedBackground
                : colors.cardBackground,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    WardrobeImage(
                        item: item, preferThumbnail: true, radius: 0),
                    if (selectionMode)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected ? colors.primary : Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.border),
                          ),
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.check,
                            size: 16,
                            color: selected
                                ? Colors.white
                                : colors.textSubtle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colors.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(item.mainCategory,
                          style: TextStyle(
                              fontSize: 10, color: colors.textSubtle)),
                    ),
                    const SizedBox(height: 4),
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.textMain)),
                    if (item.brand != null && item.brand!.isNotEmpty)
                      Text(item.brand!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: colors.textSubtle)),
                    Text(wearLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 10.5, color: colors.textSubtle)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
