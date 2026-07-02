import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/outfit.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';

/// OutfitsScreen：保存済み / AI提案 のタブ
class OutfitScreen extends ConsumerWidget {
  const OutfitScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('コーデ'),
          bottom: const TabBar(
            labelColor: AppColors.primaryDark,
            indicatorColor: AppColors.primary,
            tabs: [Tab(text: '保存済み'), Tab(text: 'AI提案')],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppColors.primary,
          onPressed: () => context.push(RouteNames.aiOutfit),
          icon: const Icon(Icons.auto_awesome, color: Colors.white),
          label: const Text('AIコーデ', style: TextStyle(color: Colors.white)),
        ),
        body: const TabBarView(
          children: [
            _OutfitList(aiGenerated: false),
            _OutfitList(aiGenerated: true),
          ],
        ),
      ),
    );
  }
}

class _OutfitList extends ConsumerWidget {
  final bool aiGenerated;
  const _OutfitList({required this.aiGenerated});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(outfitsProvider(aiGenerated));
    return async.when(
      loading: () => const AppLoading(),
      error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (outfits) {
        if (outfits.isEmpty) {
          return AppEmptyState(
            icon: Icons.style_outlined,
            title: aiGenerated ? 'AI提案コーデはまだありません' : '保存したコーデはまだありません',
            message: aiGenerated ? '「AIコーデ」から提案を受け取れます' : null,
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: outfits.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) => _OutfitTile(
            outfit: outfits[i],
            aiGenerated: aiGenerated,
          ),
        );
      },
    );
  }
}

class _OutfitTile extends ConsumerWidget {
  final Outfit outfit;
  final bool aiGenerated;
  const _OutfitTile({required this.outfit, required this.aiGenerated});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      onTap: () => context.push(RouteNames.outfitDetail, extra: outfit),
      child: Row(
        children: [
          const Icon(Icons.style, color: AppColors.primaryDark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(outfit.name ?? 'コーデ',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (outfit.scene != null)
                  Text(outfit.scene!,
                      style: const TextStyle(
                          color: AppColors.textSub, fontSize: 12)),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              outfit.favorite ? Icons.favorite : Icons.favorite_border,
              color: AppColors.primary,
            ),
            onPressed: () async {
              // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
              final repo = ref.read(outfitRepositoryProvider);
              final container =
                  ProviderScope.containerOf(context, listen: false);
              await repo.toggleFavorite(outfit.id, !outfit.favorite);
              container.invalidate(outfitsProvider(aiGenerated));
            },
          ),
        ],
      ),
    );
  }
}
