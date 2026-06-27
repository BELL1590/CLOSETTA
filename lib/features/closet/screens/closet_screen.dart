import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';
import '../widgets/category_filter_bar.dart';
import '../widgets/wardrobe_item_card.dart';

/// ClosetScreen：カテゴリタブ + アイテム一覧 + 追加（30点制限）
class ClosetScreen extends ConsumerWidget {
  const ClosetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(closetItemsProvider);
    final selected = ref.watch(selectedCategoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('クローゼット'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: CategoryFilterBar(
            selected: selected,
            onSelected: (v) =>
                ref.read(selectedCategoryProvider.notifier).state = v,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        onPressed: () => _onAdd(context, ref),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('追加', style: TextStyle(color: Colors.white)),
      ),
      body: itemsAsync.when(
        loading: () => const AppLoading(),
        error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
        data: (items) {
          if (items.isEmpty) {
            return AppEmptyState(
              icon: Icons.checkroom,
              title: 'まだ服が登録されていません',
              message: 'まずはよく着る服を3点登録してみましょう。',
              action: ElevatedButton.icon(
                onPressed: () => _onAdd(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('服を登録する'),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.68,
            ),
            itemCount: items.length,
            itemBuilder: (_, i) => WardrobeItemCard(
              item: items[i],
              onTap: () =>
                  context.push(RouteNames.itemDetail, extra: items[i].id),
            ),
          );
        },
      ),
    );
  }

  Future<void> _onAdd(BuildContext context, WidgetRef ref) async {
    final count = await ref.read(wardrobeRepositoryProvider).countItems();
    final user = await ref.read(currentProfileProvider.future);
    final limit = ref.read(billingLimitServiceProvider);
    if (!context.mounted) return;
    if (limit.isWardrobeLimitReached(user, count)) {
      context.push(RouteNames.paywall, extra: limit.wardrobeLimitMessage);
      return;
    }
    await context.push(RouteNames.itemForm);
    invalidateWardrobe(ref);
  }
}
