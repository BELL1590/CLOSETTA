import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/section_card.dart';

/// 保存済み / AI提案コーデ一覧（仕様書 6.9）
final outfitsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, bool?>((ref, ai) async {
  return ref.read(outfitRepositoryProvider).fetchOutfits(aiGenerated: ai);
});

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
          onPressed: () => context.push(AppRoutes.aiOutfit),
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
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (outfits) {
        if (outfits.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.style_outlined,
                      size: 56, color: AppColors.border),
                  const SizedBox(height: 12),
                  Text(aiGenerated ? 'AI提案コーデはまだありません' : '保存したコーデはまだありません',
                      style: const TextStyle(color: AppColors.textSub)),
                ],
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: outfits.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final o = outfits[i];
            return SectionCard(
              child: Row(
                children: [
                  const Icon(Icons.style, color: AppColors.primaryDark),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o['name']?.toString() ?? 'コーデ',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (o['scene'] != null)
                          Text(o['scene'].toString(),
                              style: const TextStyle(
                                  color: AppColors.textSub, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      (o['favorite'] == true)
                          ? Icons.favorite
                          : Icons.favorite_border,
                      color: AppColors.primary,
                    ),
                    onPressed: () async {
                      await ref.read(outfitRepositoryProvider).toggleFavorite(
                          o['id'] as String, !(o['favorite'] == true));
                      ref.invalidate(outfitsProvider(aiGenerated));
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
