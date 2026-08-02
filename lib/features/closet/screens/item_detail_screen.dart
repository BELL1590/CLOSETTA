import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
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

/// ItemDetailScreen：写真・情報・着用回数（着用単価はv1で一般ユーザー非表示）
class ItemDetailScreen extends ConsumerWidget {
  final String itemId;
  const ItemDetailScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(itemDetailProvider(itemId));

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

              // v1では着用単価（1回コスト）を一般ユーザーUIに表示しない
              // （UI-7D 補正2）。着用回数・最終着用日は個別情報として表示する。
              AppCard(
                child: Row(
                  children: [
                    _stat('着用回数',
                        item.wearCount > 0 ? '${item.wearCount}回' : '未着用'),
                    _divider(),
                    _stat('最終着用', AppDateUtils.md(item.lastWornDate)),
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
                    _info('季節',
                        item.season.isEmpty ? null : item.season.join('、')),
                    _info('シーン',
                        item.scene.isEmpty ? null : item.scene.join('、')),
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
                        final result = await context.push(RouteNames.itemForm,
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

  Future<void> _onMenu(
      BuildContext context, WidgetRef ref, String action) async {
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
                child: const Text('削除',
                    style: TextStyle(color: AppColors.warning))),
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

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7D）----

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
