import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/category_constants.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';

/// ホームの「マイクローゼット」セクション（Phase UI-1 §5）。
///
/// カテゴリごとの登録数をチップで並べ、タップでそのカテゴリに絞った
/// クローゼットへ移動する。
class MyClosetSection extends ConsumerWidget {
  const MyClosetSection({super.key});

  void _openCloset(BuildContext context, WidgetRef ref, String? category) {
    ref.read(selectedCategoryProvider.notifier).state = category;
    context.go(RouteNames.closet);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allItemsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClosettaSectionHeader(
          title: 'マイクローゼット',
          actionLabel: 'すべて見る',
          onAction: () => _openCloset(context, ref, null),
        ),
        const SizedBox(height: 8),
        itemsAsync.when(
          loading: () => const AppCard(
            child: SizedBox(
              height: 64,
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
          error: (_, __) => AppCard(
            child: ClosettaEmptyState(
              icon: Icons.error_outline,
              message: 'クローゼットを読み込めませんでした',
              actionLabel: '再読み込み',
              onAction: () => ref.invalidate(allItemsProvider),
            ),
          ),
          data: (items) => _content(context, ref, items),
        ),
      ],
    );
  }

  Widget _content(
      BuildContext context, WidgetRef ref, List<WardrobeItem> items) {
    if (items.isEmpty) {
      return AppCard(
        child: ClosettaEmptyState(
          icon: Icons.checkroom_outlined,
          message: 'まだアイテムがありません',
          description: '手持ちの服を登録すると、AIが今日のコーデを提案できます',
          actionLabel: 'アイテムを登録する',
          onAction: () => context.push(RouteNames.itemForm),
        ),
      );
    }

    final counts = <String, int>{};
    for (final i in items) {
      counts[i.mainCategory] = (counts[i.mainCategory] ?? 0) + 1;
    }
    // カテゴリの並び順はタクソノミーに従い、0件は出さない。
    final ordered = [
      for (final c in CategoryConstants.mainCategories)
        if ((counts[c] ?? 0) > 0) c,
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ClosettaChip(
                label: 'すべて ${items.length}',
                selected: true,
                onTap: () => _openCloset(context, ref, null),
              ),
              for (final c in ordered)
                ClosettaChip(
                  label: '$c ${counts[c]}',
                  onTap: () => _openCloset(context, ref, c),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ClosettaSecondaryButton(
            label: 'アイテムを追加',
            icon: Icons.add,
            onPressed: () => context.push(RouteNames.itemForm),
          ),
        ],
      ),
    );
  }
}
