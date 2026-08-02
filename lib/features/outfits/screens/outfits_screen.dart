import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/outfit.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/closetta_outfit_parts.dart';

/// テスト・実機での識別用キー。
class OutfitScreenKeys {
  const OutfitScreenKeys._();
  static const savedTab = Key('outfitTabSaved');
  static const aiTab = Key('outfitTabAi');
}

/// OutfitsScreen（Phase UI-4 Part A）：提案タブの入口。
///
/// AIコーデ作成CTA ＋ 保存済み / AI提案 の切り替え ＋ コーデ一覧。
/// 取得仕様（outfitsProvider(aiGenerated)）は変更しない。
class OutfitScreen extends ConsumerStatefulWidget {
  const OutfitScreen({super.key});

  @override
  ConsumerState<OutfitScreen> createState() => _OutfitScreenState();
}

class _OutfitScreenState extends ConsumerState<OutfitScreen> {
  /// false = 保存済み / true = AI提案
  bool _aiGenerated = false;

  void _openAiOutfit() => context.push(RouteNames.aiOutfit);

  @override
  Widget build(BuildContext context) {
    const tokens = DesignTokens.brand;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'コーデ',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '手持ちの服をもっと楽しもう',
                    style: TextStyle(
                        fontSize: 12, color: ClosettaBrand.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  tokens.screenPadding, 16, tokens.screenPadding, 0),
              child: _heroCta(),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.screenPadding),
              child: _segmentedControl(),
            ),
            const SizedBox(height: 12),
            Expanded(child: _OutfitList(aiGenerated: _aiGenerated)),
          ],
        ),
      ),
    );
  }

  /// AIコーデ作成のヒーローカード（§4）。
  Widget _heroCta() {
    return Semantics(
      button: true,
      label: 'AIコーデを作る',
      child: Material(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openAiOutfit,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome,
                        size: 20, color: ClosettaBrand.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '今日のコーデをAIに相談',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'シーンや天気に合わせて、手持ちの服から提案します',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: ClosettaBrand.textSecondary),
                ),
                const SizedBox(height: 16),
                ClosettaPrimaryButton(
                  label: 'AIコーデを作る',
                  icon: Icons.auto_awesome,
                  onPressed: _openAiOutfit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 保存済み / AI提案 のセグメントコントロール（§5）。
  Widget _segmentedControl() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: ClosettaBrand.secondarySurface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          Expanded(child: _segment(OutfitScreenKeys.savedTab, '保存済み', false)),
          Expanded(child: _segment(OutfitScreenKeys.aiTab, 'AI提案', true)),
        ],
      ),
    );
  }

  Widget _segment(Key key, String label, bool value) {
    final selected = _aiGenerated == value;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        key: key,
        color: selected ? ClosettaBrand.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _aiGenerated = value),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : ClosettaBrand.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutfitList extends ConsumerWidget {
  final bool aiGenerated;
  const _OutfitList({required this.aiGenerated});

  void _openAiOutfit(BuildContext context) => context.push(RouteNames.aiOutfit);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(outfitsProvider(aiGenerated));
    final owned =
        ref.watch(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];

    return RefreshIndicator(
      onRefresh: () async {
        // 対象の一覧だけを更新する（無関係な Provider は触らない）。
        ref.invalidate(outfitsProvider(aiGenerated));
        await ref.read(outfitsProvider(aiGenerated).future);
      },
      child: async.when(
        loading: () => const _OutfitListSkeleton(),
        // 技術的なエラー全文は画面に出さない（§7）。
        error: (_, __) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            AppCard(
              child: ClosettaEmptyState(
                icon: Icons.cloud_off_outlined,
                message: 'コーデを読み込めませんでした',
                description: '通信状態を確認して、もう一度お試しください。',
                actionLabel: '再読み込み',
                onAction: () => ref.invalidate(outfitsProvider(aiGenerated)),
              ),
            ),
          ],
        ),
        data: (outfits) {
          if (outfits.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                AppCard(
                  child: ClosettaEmptyState(
                    icon: Icons.style_outlined,
                    message:
                        aiGenerated ? 'AI提案コーデはまだありません' : '保存したコーデはまだありません',
                    description: aiGenerated
                        ? '手持ちのアイテムから、今日のコーデを作ってみましょう'
                        : '気に入ったコーデを保存して、あとから見返せます',
                    actionLabel: 'AIコーデを作る',
                    onAction: () => _openAiOutfit(context),
                  ),
                ),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            itemCount: outfits.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => OutfitListCard(
              outfit: outfits[i],
              aiGenerated: aiGenerated,
              owned: owned,
            ),
          );
        },
      ),
    );
  }
}

/// コーデ一覧のカード（§6）。構成アイテムの画像を主役にする。
class OutfitListCard extends ConsumerStatefulWidget {
  const OutfitListCard({
    super.key,
    required this.outfit,
    required this.aiGenerated,
    required this.owned,
  });

  final Outfit outfit;
  final bool aiGenerated;
  final List<WardrobeItem> owned;

  @override
  ConsumerState<OutfitListCard> createState() => _OutfitListCardState();
}

class _OutfitListCardState extends ConsumerState<OutfitListCard> {
  /// お気に入り切り替えの二重実行防止。
  bool _togglingFavorite = false;

  Future<void> _toggleFavorite() async {
    if (_togglingFavorite) return;
    setState(() => _togglingFavorite = true);
    // await 前に依存を退避（await 後は ref を触らない）
    final repo = ref.read(outfitRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final next = !widget.outfit.favorite;
    try {
      await repo.toggleFavorite(widget.outfit.id, next);
      container.invalidate(outfitsProvider(widget.aiGenerated));
    } catch (e) {
      debugPrint('[outfits] お気に入り更新に失敗 type=${e.runtimeType}');
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('お気に入りを更新できませんでした。もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _togglingFavorite = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final outfit = widget.outfit;
    final items = resolveOutfitItems(
      outfit.items.map((e) => e.wardrobeItemId).toList(),
      widget.owned,
    );
    final favorite = outfit.favorite;

    return AppCard(
      onTap: () => context.push(RouteNames.outfitDetail, extra: outfit),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClosettaOutfitItems(items: items, showLabels: false),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outfit.name ?? 'コーデ',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w800,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                    if (outfit.scene != null && outfit.scene!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        outfit.scene!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: ClosettaBrand.textSecondary),
                      ),
                    ],
                    if (outfit.aiGenerated) ...[
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: ClosettaChip(
                            label: 'AI提案', icon: Icons.auto_awesome),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: favorite ? 'お気に入り解除' : 'お気に入りに追加',
                child: IconButton(
                  onPressed: _togglingFavorite ? null : _toggleFavorite,
                  iconSize: 22,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: Icon(
                    favorite ? Icons.favorite : Icons.favorite_border,
                    color: favorite
                        ? ClosettaBrand.primary
                        : ClosettaBrand.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 読み込み中のカード型スケルトン（真っ白にしない）。
class _OutfitListSkeleton extends StatelessWidget {
  const _OutfitListSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ClosettaOutfitItems(items: [], showLabels: false),
            const SizedBox(height: 12),
            Container(
              height: 12,
              width: 140,
              decoration: BoxDecoration(
                color: ClosettaBrand.secondarySurface,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
