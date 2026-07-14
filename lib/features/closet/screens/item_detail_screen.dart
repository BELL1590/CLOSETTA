import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../share_card/share_card_sheet.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/wardrobe_image.dart';

final itemDetailProvider =
    FutureProvider.family<WardrobeItem?, String>((ref, id) async {
  return ref.read(wardrobeRepositoryProvider).fetchItem(id);
});

/// ItemDetailScreen：写真・情報・着用回数・1回あたりコスト
class ItemDetailScreen extends ConsumerWidget {
  final String itemId;
  const ItemDetailScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(itemDetailProvider(itemId));

    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-7D）。
    // item 取得・着用記録・共有・削除は standard と同じ処理を共有する。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context, ref, async);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('アイテム詳細'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => _onMenu(context, ref, v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'archive', child: Text('アーカイブ')),
              PopupMenuItem(value: 'delete', child: Text('削除')),
            ],
          ),
        ],
      ),
      body: async.when(
        loading: () => const AppLoading(),
        error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
        data: (item) {
          if (item == null) return const Center(child: Text('見つかりませんでした'));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: WardrobeImage(item: item),
              ),
              const SizedBox(height: 16),
              Text(item.itemName ?? item.mainCategory,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                  '${item.mainCategory}${item.subCategory != null ? ' / ${item.subCategory}' : ''}',
                  style: const TextStyle(color: AppColors.textSub)),
              const SizedBox(height: 16),

              AppCard(
                child: Row(
                  children: [
                    _stat('着用回数',
                        item.wearCount > 0 ? '${item.wearCount}回' : '未着用'),
                    _divider(),
                    _stat('最終着用', AppDateUtils.md(item.lastWornDate)),
                    _divider(),
                    _stat(
                        '1回コスト',
                        item.costPerWear != null
                            ? PriceUtils.yen(item.costPerWear!.round())
                            : '—'),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              AppCard(
                child: Column(
                  children: [
                    _info('ブランド', item.brand),
                    _info('色', item.color),
                    _info('柄', item.pattern),
                    _info('素材', item.material),
                    _info('購入価格', PriceUtils.yen(item.purchasePrice)),
                    _info('購入日', AppDateUtils.ymd(item.purchaseDate)),
                    _info('季節', item.season.isEmpty ? null : item.season.join('、')),
                    _info('シーン', item.scene.isEmpty ? null : item.scene.join('、')),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (item.weatherTagLabels.isNotEmpty)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle('天候適性タグ'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: item.weatherTagLabels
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
                    child: AppOutlinedButton(
                      label: '編集',
                      icon: Icons.edit_outlined,
                      onPressed: () async {
                        // await 前に container を退避（dispose 後も安全）
                        final container =
                            ProviderScope.containerOf(context, listen: false);
                        final result = await context.push(
                            RouteNames.itemForm,
                            extra: item);
                        // Rose 編集画面の削除導線から削除された場合は詳細も閉じる
                        if (result == 'deleted') {
                          if (context.mounted) context.pop();
                          return;
                        }
                        container.invalidate(itemDetailProvider(itemId));
                        invalidateWardrobe(container);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppButton(
                      label: '着用記録',
                      icon: Icons.event_available_outlined,
                      onPressed: () => context.push(RouteNames.wearLog),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppOutlinedButton(
                label: '共有カードを作る',
                icon: Icons.ios_share,
                onPressed: () => showShareCardSheet(
                    context, ref, ShareCardPayload.fromItem(item)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _onMenu(BuildContext context, WidgetRef ref, String action) async {
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final repo = ref.read(wardrobeRepositoryProvider);
    final current = ref.read(itemDetailProvider(itemId)).valueOrNull;
    final container = ProviderScope.containerOf(context, listen: false);
    if (action == 'archive') {
      await repo.archiveItem(itemId);
      evictWardrobeImageCache(container,
          imageStoragePath: current?.imageStoragePath,
          thumbnailStoragePath: current?.thumbnailStoragePath,
          itemId: itemId);
      invalidateWardrobe(container);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('アーカイブしました')));
        context.pop();
      }
      return;
    }
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('削除しますか？'),
          content: const Text('このアイテムを削除します。着用記録も一緒に削除されます。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('キャンセル')),
            TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('削除', style: TextStyle(color: AppColors.warning))),
          ],
        ),
      );
      if (ok == true && context.mounted) {
        await _performDelete(context, ref, current);
      }
    }
  }

  /// アイテム削除の実処理（DB削除・Storage削除・キャッシュ破棄・一覧更新・pop）。
  /// standard のメニューと Rose の危険操作ゾーンで共有する（処理は複製しない）。
  Future<void> _performDelete(
      BuildContext context, WidgetRef ref, WardrobeItem? current) async {
    final repo = ref.read(wardrobeRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    await repo.deleteItem(itemId);
    evictWardrobeImageCache(container,
        imageStoragePath: current?.imageStoragePath,
        thumbnailStoragePath: current?.thumbnailStoragePath,
        itemId: itemId);
    invalidateWardrobe(container);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('削除しました')));
      context.pop();
    }
  }

  // ---- 共有アクション（standard / Rose 共通の処理を呼ぶ）----

  /// 編集画面へ遷移。戻り値 'deleted' なら詳細も閉じる（UI-4 の削除導線対応）。
  Future<void> _openEdit(
      BuildContext context, WidgetRef ref, WardrobeItem item) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final result = await context.push(RouteNames.itemForm, extra: item);
    if (result == 'deleted') {
      if (context.mounted) context.pop();
      return;
    }
    container.invalidate(itemDetailProvider(itemId));
    invalidateWardrobe(container);
  }

  /// 今日着た：既存の着用記録フローへ（このアイテムを事前選択）。
  void _recordWear(BuildContext context, WardrobeItem item) {
    context.push(RouteNames.wearLog, extra: {
      'item_ids': [item.id]
    });
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7D）----

  Widget _buildRose(BuildContext context, WidgetRef ref,
      AsyncValue<WardrobeItem?> async) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('アイテム詳細'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'その他',
            onSelected: (v) => _onMenu(context, ref, v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'archive', child: Text('アーカイブ')),
              PopupMenuItem(value: 'delete', child: Text('削除')),
            ],
          ),
        ],
      ),
      body: async.when(
        loading: () => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text('アイテム情報を読み込んでいます',
                  style: TextStyle(color: colors.textSubtle)),
            ],
          ),
        ),
        error: (e, __) => Center(
          child: Text('アイテム情報を読み込めませんでした',
              style: TextStyle(color: colors.textSubtle)),
        ),
        data: (item) {
          if (item == null) return _roseNotFound(context, colors);
          return _roseBody(context, ref, colors, item);
        },
      ),
    );
  }

  Widget _roseNotFound(BuildContext context, ColorTokens colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off, size: 44, color: colors.textSubtle),
          const SizedBox(height: 12),
          Text('アイテムが見つかりません',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => context.pop(),
            child: const Text('クローゼットへ戻る'),
          ),
        ],
      ),
    );
  }

  Widget _roseBody(BuildContext context, WidgetRef ref, ColorTokens colors,
      WardrobeItem item) {
    final tags = <String>[
      ...item.season,
      ...item.scene,
      ...item.weatherTagLabels,
      ...item.trendTags,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        // メイン画像（surfaceSoft・角丸22・比率統一・Semanticsにアイテム名）
        Semantics(
          label: item.itemName ?? item.mainCategory,
          image: true,
          child: Container(
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(
              aspectRatio: 1,
              child: WardrobeImage(item: item),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 見出し（名前・カテゴリChip・ブランド）
        Text(item.itemName ?? item.mainCategory,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textMain)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _roseChip(colors,
                [item.mainCategory, item.subCategory]
                    .where((e) => e != null && e.isNotEmpty)
                    .join(' / ')),
            if (item.brand != null && item.brand!.isNotEmpty)
              Text(item.brand!,
                  style: TextStyle(fontSize: 13, color: colors.textSubtle)),
          ],
        ),
        const SizedBox(height: 16),

        // クイックアクション（Wrap で狭幅でも折り返す）
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _roseAction(colors, Icons.event_available_outlined, '今日着た',
                filled: true, onTap: () => _recordWear(context, item)),
            _roseAction(colors, Icons.edit_outlined, '編集',
                onTap: () => _openEdit(context, ref, item)),
            _roseAction(colors, Icons.ios_share, '共有',
                onTap: () => showShareCardSheet(
                    context, ref, ShareCardPayload.fromItem(item))),
          ],
        ),
        const SizedBox(height: 16),

        // 着用サマリー
        _roseSection(colors, '着用サマリー', _roseWearSummary(context, colors, item)),

        // 基本情報
        _roseSection(colors, '基本情報', [
          _roseInfo(colors, 'カテゴリ', item.mainCategory),
          _roseInfo(colors, 'サブカテゴリ', item.subCategory),
          _roseInfo(colors, '色', item.color),
          _roseInfo(colors, '柄', item.pattern),
          _roseInfo(colors, '素材', item.material),
          _roseInfo(colors, '状態', item.conditionStatus),
        ]),

        // タグ（季節・シーン・天候・トレンド）
        if (tags.isNotEmpty)
          _roseSection(colors, 'タグ', [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final t in tags) _roseChip(colors, t)],
            ),
          ]),

        // 購入情報
        if (item.purchasePrice != null ||
            item.purchaseDate != null ||
            (item.purchaseStoreMemo?.isNotEmpty ?? false))
          _roseSection(colors, '購入情報', [
            _roseInfo(colors, '購入金額', PriceUtils.yen(item.purchasePrice)),
            _roseInfo(colors, '購入日', AppDateUtils.ymd(item.purchaseDate)),
            _roseInfo(colors, '購入先', item.purchaseStoreMemo),
          ]),

        // メモ（空なら非表示）
        if (item.memo != null && item.memo!.isNotEmpty)
          _roseSection(colors, 'メモ', [
            Text(item.memo!,
                style: TextStyle(height: 1.6, color: colors.textMain)),
          ]),

        const SizedBox(height: 8),
        // アイテム削除（最下部の危険操作）
        Center(
          child: TextButton.icon(
            onPressed: () => _confirmDeleteRose(context, ref, item),
            style: TextButton.styleFrom(foregroundColor: AppColors.warning),
            icon: const Icon(Icons.delete_outline),
            label: const Text('このアイテムを削除'),
          ),
        ),
      ],
    );
  }

  List<Widget> _roseWearSummary(
      BuildContext context, ColorTokens colors, WardrobeItem item) {
    if (item.wearCount <= 0) {
      return [
        Row(
          children: [
            Icon(Icons.checkroom_outlined, color: colors.primaryDark),
            const SizedBox(width: 10),
            Expanded(
              child: Text('まだ着用記録がありません',
                  style: TextStyle(color: colors.textSubtle)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppButton(
          label: '今日着たことを記録',
          onPressed: () => _recordWear(context, item),
        ),
      ];
    }
    return [
      Semantics(
        container: true,
        child: Row(
          children: [
            Expanded(
                child: _roseStat(colors, '着用回数', '${item.wearCount}回')),
            _roseStatDivider(colors),
            Expanded(
                child: _roseStat(
                    colors, '最終着用', AppDateUtils.md(item.lastWornDate))),
            _roseStatDivider(colors),
            Expanded(
                child: _roseStat(
                    colors,
                    '1回コスト',
                    item.costPerWear != null
                        ? PriceUtils.yen(item.costPerWear!.round())
                        : '—')),
          ],
        ),
      ),
    ];
  }

  Future<void> _confirmDeleteRose(
      BuildContext context, WidgetRef ref, WardrobeItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('このアイテムを削除しますか？'),
        content: const Text('この操作は取り消せません。着用記録も一緒に削除されます。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除する',
                  style: TextStyle(color: AppColors.warning))),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _performDelete(context, ref, item);
    }
  }

  Widget _roseSection(ColorTokens colors, String title, List<Widget> body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.textSubtle)),
          ),
          AppCard(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
          ),
        ],
      ),
    );
  }

  Widget _roseInfo(ColorTokens colors, String label, String? value) {
    if (value == null || value.isEmpty || value == '—') {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: colors.textSubtle)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: colors.textMain)),
          ),
        ],
      ),
    );
  }

  Widget _roseChip(ColorTokens colors, String text) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 12, color: colors.primaryDark)),
    );
  }

  Widget _roseAction(ColorTokens colors, IconData icon, String label,
      {bool filled = false, required VoidCallback onTap}) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon,
            size: 18,
            color: filled ? Colors.white : colors.primaryDark),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: filled ? Colors.white : colors.primaryDark)),
      ],
    );
    // タップ領域は高さ44以上を確保
    return SizedBox(
      height: 44,
      child: filled
          ? ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
              child: child,
            )
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: colors.border),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
              child: child,
            ),
    );
  }

  Widget _roseStat(ColorTokens colors, String label, String value) => Column(
        children: [
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(fontSize: 11, color: colors.textSubtle)),
        ],
      );

  Widget _roseStatDivider(ColorTokens colors) =>
      Container(width: 1, height: 32, color: colors.border);

  Widget _stat(String label, String value) => Expanded(
        child: Column(
          children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
          ],
        ),
      );

  Widget _divider() => Container(width: 1, height: 32, color: AppColors.border);

  Widget _info(String label, String? value) {
    if (value == null || value.isEmpty || value == '—') {
      return const SizedBox.shrink();
    }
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
