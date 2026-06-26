import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/wardrobe_item.dart';
import '../../shared/widgets/item_thumbnail.dart';

/// ClosetScreen（仕様書 6.6）カテゴリタブ + 一覧 + 追加
class ClosetScreen extends ConsumerWidget {
  const ClosetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(wardrobeItemsProvider);
    final selectedCategory = ref.watch(selectedCategoryProvider);

    final tabs = ['すべて', ...AppConstants.mainCategories];

    return Scaffold(
      appBar: AppBar(
        title: const Text('クローゼット'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: tabs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final label = tabs[i];
                final value = i == 0 ? null : label;
                final selected = selectedCategory == value;
                return Center(
                  child: ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    onSelected: (_) => ref
                        .read(selectedCategoryProvider.notifier)
                        .state = value,
                  ),
                );
              },
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        onPressed: () async {
          // Free 30点制限チェック
          final count = await ref.read(wardrobeRepositoryProvider).countItems();
          final user = await ref.read(currentUserProvider.future);
          if (!context.mounted) return;
          if (user != null &&
              !user.isPremium &&
              count >= FreeLimits.wardrobeItems) {
            context.push(AppRoutes.paywall,
                extra: '無料プランの登録上限（${FreeLimits.wardrobeItems}点）に達しました。');
            return;
          }
          if (context.mounted) {
            await context.push(AppRoutes.itemForm);
            ref.invalidate(wardrobeItemsProvider);
            ref.invalidate(allWardrobeItemsProvider);
          }
        },
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('追加', style: TextStyle(color: Colors.white)),
      ),
      body: itemsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
        data: (items) {
          if (items.isEmpty) return const _EmptyCloset();
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.74,
            ),
            itemCount: items.length,
            itemBuilder: (_, i) => _ItemCard(item: items[i]),
          );
        },
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final WardrobeItem item;
  const _ItemCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push(AppRoutes.itemDetail, extra: item.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ItemThumbnail(imageUrl: item.imageUrl, category: item.mainCategory),
          ),
          const SizedBox(height: 6),
          Text(
            item.itemName ?? item.mainCategory,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Text(
            item.wearCount > 0 ? '着用 ${item.wearCount}回' : '未着用',
            style: const TextStyle(color: AppColors.textSub, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _EmptyCloset extends StatelessWidget {
  const _EmptyCloset();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.checkroom, size: 64, color: AppColors.border),
            SizedBox(height: 16),
            Text('まだアイテムがありません',
                style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('右下の追加ボタンから服や小物を登録しましょう',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSub)),
          ],
        ),
      ),
    );
  }
}
