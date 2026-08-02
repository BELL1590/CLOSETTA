import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/outfit.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/closetta_outfit_parts.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../../share_card/share_card_sheet.dart';

/// OutfitDetailScreen（Phase UI-4 Part D）。
///
/// 使用アイテムを画像主役で見せ、着用記録・共有への導線を下部に固定する。
/// 既存の extra（outfit_id / item_ids）と共有 payload は変更しない。
class OutfitDetailScreen extends ConsumerWidget {
  final Outfit outfit;
  const OutfitDetailScreen({super.key, required this.outfit});

  List<String> get _itemIds =>
      outfit.items.map((e) => e.wardrobeItemId).toList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const tokens = DesignTokens.brand;
    final itemsAsync = ref.watch(allItemsProvider);
    final title = outfit.name ?? 'コーデ';

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      bottomNavigationBar: _actions(context, ref),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClosettaScreenHeader(
              title: 'コーデ詳細',
              onBack: () => context.pop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                    tokens.screenPadding, 4, tokens.screenPadding, 32),
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  if (outfit.scene != null || outfit.aiGenerated) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (outfit.scene != null && outfit.scene!.isNotEmpty)
                          ClosettaChip(label: outfit.scene!),
                        if (outfit.aiGenerated)
                          const ClosettaChip(
                              label: 'AI提案', icon: Icons.auto_awesome),
                      ],
                    ),
                  ],
                  SizedBox(height: tokens.sectionGap),
                  const ClosettaSectionHeader(title: '使用アイテム'),
                  const SizedBox(height: 8),
                  _items(context, itemsAsync),
                  if (outfit.aiComment != null &&
                      outfit.aiComment!.trim().isNotEmpty) ...[
                    SizedBox(height: tokens.sectionGap),
                    ClosettaOutfitReasonCard(
                      title: 'このコーデのポイント',
                      body: outfit.aiComment!,
                      icon: Icons.favorite_outline,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 使用アイテム（読み込み中はスケルトン・削除済みは安全に除外）。
  Widget _items(
      BuildContext context, AsyncValue<List<WardrobeItem>> itemsAsync) {
    return itemsAsync.when(
      loading: () => const AppCard(
        child: ClosettaOutfitItems(items: [], showLabels: false),
      ),
      // 技術エラーは出さない。
      error: (_, __) => const AppCard(
        child: Text(
          'アイテム情報を表示できません',
          style: TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
        ),
      ),
      data: (owned) {
        final used = resolveOutfitItems(_itemIds, owned);
        if (used.isEmpty) {
          return const AppCard(
            child: Text(
              'アイテム情報を表示できません',
              style:
                  TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
            ),
          );
        }
        return AppCard(
          child: ClosettaOutfitItems(
            items: used,
            slots: used.length > 3 ? 3 : used.length,
            onTapItem: (item) => openItemDetail(context, item),
          ),
        );
      },
    );
  }

  /// 下部固定の操作（着用記録 primary / 共有 outlined）。
  Widget _actions(BuildContext context, WidgetRef ref) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ClosettaBrand.surface,
        border: Border(top: BorderSide(color: ClosettaBrand.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaPrimaryButton(
                label: '着用を記録',
                icon: Icons.event_available_outlined,
                onPressed: () => context.push(RouteNames.wearLog, extra: {
                  'outfit_id': outfit.id,
                  'item_ids': _itemIds,
                }),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _share(context, ref),
                icon: const Icon(Icons.ios_share, size: 16),
                label: const Text('共有する'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _share(BuildContext context, WidgetRef ref) {
    final owned =
        ref.read(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final items = resolveOutfitItems(_itemIds, owned);
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('共有できるアイテムがありませんでした。')),
      );
      return;
    }
    showShareCardSheet(
      context,
      ref,
      ShareCardPayload.fromOutfit(
        title: outfit.name ?? 'コーデ',
        items: items,
      ),
    );
  }
}
