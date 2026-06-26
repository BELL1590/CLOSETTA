import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/wardrobe_item.dart';
import '../../shared/widgets/item_thumbnail.dart';
import '../../shared/widgets/section_card.dart';

/// ItemDetailScreen（仕様書 6.8）
final itemDetailProvider =
    FutureProvider.family<WardrobeItem?, String>((ref, id) async {
  return ref.read(wardrobeRepositoryProvider).fetchItem(id);
});

class ItemDetailScreen extends ConsumerWidget {
  final String itemId;
  const ItemDetailScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(itemDetailProvider(itemId));

    return Scaffold(
      appBar: AppBar(title: const Text('アイテム詳細')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
        data: (item) {
          if (item == null) return const Center(child: Text('見つかりませんでした'));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ItemThumbnail(
                    imageUrl: item.imageUrl, category: item.mainCategory),
              ),
              const SizedBox(height: 16),
              Text(item.itemName ?? item.mainCategory,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${item.mainCategory}${item.subCategory != null ? ' / ${item.subCategory}' : ''}',
                  style: const TextStyle(color: AppColors.textSub)),
              const SizedBox(height: 16),

              // 着用 / コスパ
              SectionCard(
                child: Row(
                  children: [
                    _stat('着用回数',
                        item.wearCount > 0 ? '${item.wearCount}回' : '未着用'),
                    _divider(),
                    _stat(
                        '最終着用',
                        item.lastWornDate != null
                            ? DateFormat('M/d').format(item.lastWornDate!)
                            : '—'),
                    _divider(),
                    _stat('1回コスト', _costLabel(item)),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              SectionCard(
                child: Column(
                  children: [
                    _info('ブランド', item.brand),
                    _info('色', item.color),
                    _info('柄', item.pattern),
                    _info('素材', item.material),
                    _info('購入価格',
                        item.purchasePrice != null ? '¥${item.purchasePrice}' : null),
                    _info(
                        '購入日',
                        item.purchaseDate != null
                            ? DateFormat('yyyy/M/d').format(item.purchaseDate!)
                            : null),
                    _info('季節', item.season.isEmpty ? null : item.season.join('、')),
                    _info('シーン', item.scene.isEmpty ? null : item.scene.join('、')),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (_weatherTags(item).isNotEmpty)
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle('天候適性タグ'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _weatherTags(item)
                            .map((t) => Chip(label: Text(t)))
                            .toList(),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await context.push(AppRoutes.itemForm, extra: item);
                        ref.invalidate(itemDetailProvider(itemId));
                        ref.invalidate(wardrobeItemsProvider);
                        ref.invalidate(allWardrobeItemsProvider);
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('編集'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => context.push(AppRoutes.wearLog),
                      icon: const Icon(Icons.event_available_outlined),
                      label: const Text('着用記録'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  String _costLabel(WardrobeItem item) {
    final c = item.costPerWear;
    if (c == null) return '—';
    return '¥${c.round()}';
  }

  List<String> _weatherTags(WardrobeItem item) {
    return [
      if (item.isWaterproof) '防水',
      if (item.isWarm) '防寒',
      if (item.isBreathable) '通気',
      if (item.uvProtection) 'UV対策',
      if (item.travelFriendly) '旅行向き',
      if (item.commuteFriendly) '通勤向き',
    ];
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
        ],
      ),
    );
  }

  Widget _divider() =>
      Container(width: 1, height: 32, color: AppColors.border);

  Widget _info(String label, String? value) {
    if (value == null || value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label,
                style: const TextStyle(color: AppColors.textSub, fontSize: 13)),
          ),
          Expanded(
              child: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}
