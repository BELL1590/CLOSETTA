import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../../share_card/share_card_sheet.dart';

final itemDetailProvider =
    FutureProvider.family<WardrobeItem?, String>((ref, id) async {
  return ref.read(wardrobeRepositoryProvider).fetchItem(id);
});

/// ItemDetailScreen（Phase UI-3 Part B）。
///
/// 写真を主役に、着用情報・属性・操作を整理する。
/// 着用単価（1回コスト）はv1の一般ユーザーUIには表示しない。
class ItemDetailScreen extends ConsumerStatefulWidget {
  final String itemId;
  const ItemDetailScreen({super.key, required this.itemId});

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  /// アーカイブ・削除の二重実行防止。
  bool _busy = false;

  String get itemId => widget.itemId;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(itemDetailProvider(itemId));

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClosettaScreenHeader(
              title: 'アイテム詳細',
              onBack: _busy ? null : () => context.pop(),
              trailing: PopupMenuButton<String>(
                enabled: !_busy,
                tooltip: 'その他の操作',
                onSelected: _onMenu,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'archive', child: Text('アーカイブ')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('削除',
                        style: TextStyle(color: ClosettaDangerButton.danger)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const _DetailSkeleton(),
                // 技術的なエラー全文は画面に出さない（§23）。
                error: (_, __) => _message(
                  icon: Icons.cloud_off_outlined,
                  message: 'アイテムを読み込めませんでした',
                  description: '通信状態を確認して、もう一度お試しください。',
                  actionLabel: '再読み込み',
                  onAction: () => ref.invalidate(itemDetailProvider(itemId)),
                ),
                data: (item) {
                  if (item == null) {
                    return _message(
                      icon: Icons.search_off,
                      message: 'アイテムが見つかりません',
                      description: '削除されたか、表示できなくなった可能性があります。',
                      actionLabel: 'クローゼットへ戻る',
                      onAction: () => context.pop(),
                    );
                  }
                  return _body(item);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String message,
    required String description,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        AppCard(
          child: ClosettaEmptyState(
            icon: icon,
            message: message,
            description: description,
            actionLabel: actionLabel,
            onAction: onAction,
          ),
        ),
      ],
    );
  }

  Widget _body(WardrobeItem item) {
    const tokens = DesignTokens.brand;
    final infoRows = <(String, String?)>[
      ('ブランド', item.brand),
      ('色', item.color),
      ('柄', item.pattern),
      ('素材', item.material),
      ('購入価格', PriceUtils.yen(item.purchasePrice)),
      ('購入日', AppDateUtils.ymd(item.purchaseDate)),
      ('購入したお店', item.purchaseStoreMemo),
      ('状態', item.conditionStatus),
      ('メモ', item.memo),
    ].where((e) => _has(e.$2)).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(
          tokens.screenPadding, 4, tokens.screenPadding, 40),
      children: [
        // 写真（画像なし・失敗でもプレースホルダー）
        AspectRatio(
          aspectRatio: 4 / 5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: ClosettaBrand.secondarySurface,
              child: WardrobeImage(item: item, radius: 0),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          item.itemName ?? item.mainCategory,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 20,
            height: 1.3,
            fontWeight: FontWeight.w800,
            color: ClosettaBrand.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _has(item.subCategory)
              ? '${item.mainCategory} / ${item.subCategory}'
              : item.mainCategory,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style:
              const TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary),
        ),
        SizedBox(height: tokens.sectionGap),

        // 着用情報（着用単価は表示しない）
        AppCard(
          child: Row(
            children: [
              _stat('着用回数', item.wearCount > 0 ? '${item.wearCount}回' : '未着用'),
              const SizedBox(
                width: 1,
                height: 36,
                child: ColoredBox(color: ClosettaBrand.border),
              ),
              _stat('最終着用', AppDateUtils.md(item.lastWornDate)),
            ],
          ),
        ),

        // 季節・シーン・特徴はチップで
        if (item.season.isNotEmpty) ...[
          SizedBox(height: tokens.sectionGap),
          _chipSection('季節', item.season),
        ],
        if (item.scene.isNotEmpty) ...[
          SizedBox(height: tokens.sectionGap),
          _chipSection('シーン', item.scene),
        ],
        if (item.weatherTagLabels.isNotEmpty) ...[
          SizedBox(height: tokens.sectionGap),
          _chipSection('アイテムの特徴', item.weatherTagLabels),
        ],

        // 値のある項目だけを情報行で表示（空なら空カードを出さない）
        if (infoRows.isNotEmpty) ...[
          SizedBox(height: tokens.sectionGap),
          const ClosettaSectionHeader(title: '基本情報'),
          const SizedBox(height: 8),
          AppCard(
            child: Column(
              children: [
                for (final r in infoRows) _info(r.$1, r.$2!),
              ],
            ),
          ),
        ],

        SizedBox(height: tokens.sectionGap),
        Row(
          children: [
            Expanded(
              child: ClosettaSecondaryButton(
                label: '編集する',
                icon: Icons.edit_outlined,
                onPressed: _busy ? null : () => _onEdit(item),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ClosettaPrimaryButton(
                label: '着用を記録',
                icon: Icons.event_available_outlined,
                onPressed: _busy
                    ? null
                    : () => context.push(RouteNames.wearLog, extra: {
                          'item_ids': [item.id],
                        }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => showShareCardSheet(
                  context, ref, ShareCardPayload.fromItem(item)),
          icon: const Icon(Icons.ios_share, size: 18),
          label: const Text('共有カードを作る'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
          ),
        ),
      ],
    );
  }

  bool _has(String? v) => v != null && v.isNotEmpty && v != '—';

  Widget _chipSection(String title, List<String> values) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClosettaSectionHeader(title: title),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final v in values) ClosettaChip(label: v)],
        ),
      ],
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: Column(
          children: [
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                )),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11, color: ClosettaBrand.textSecondary)),
          ],
        ),
      );

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12, color: ClosettaBrand.textSecondary)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: ClosettaBrand.textPrimary,
                )),
          ),
        ],
      ),
    );
  }

  /// 編集へ遷移し、戻ったら詳細と一覧を更新する。
  Future<void> _onEdit(WardrobeItem item) async {
    // await 前に container を退避（dispose 後も安全）
    final container = ProviderScope.containerOf(context, listen: false);
    final result = await context.push(RouteNames.itemForm, extra: item);
    // 編集画面側で削除された場合は詳細も閉じる。
    if (result == 'deleted') {
      if (mounted) context.pop();
      return;
    }
    container.invalidate(itemDetailProvider(itemId));
    invalidateWardrobe(container);
  }

  Future<void> _onMenu(String action) async {
    if (_busy) return;
    if (action == 'archive') return _onArchive();
    if (action == 'delete') return _onDelete();
  }

  Future<void> _onArchive() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('アーカイブしますか？'),
        content: const Text('クローゼットの一覧に表示されなくなります。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('アーカイブする')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    // await 前に依存を退避（await 後は ref を触らない）
    final repo = ref.read(wardrobeRepositoryProvider);
    final current = ref.read(itemDetailProvider(itemId)).valueOrNull;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.archiveItem(itemId);
      evictWardrobeImageCache(container,
          imageStoragePath: current?.imageStoragePath,
          thumbnailStoragePath: current?.thumbnailStoragePath,
          itemId: itemId);
      invalidateWardrobe(container);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('アーカイブしました')));
      context.pop();
    } catch (e) {
      debugPrint('[item-detail] アーカイブ失敗 type=${e.runtimeType}');
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(const SnackBar(
          content: Text('アーカイブできませんでした。通信状態を確認して、もう一度お試しください。')));
    }
  }

  Future<void> _onDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('このアイテムを削除しますか？'),
        content: const Text('着用記録も一緒に削除されます。この操作は元に戻せません。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除する',
                  style: TextStyle(color: ClosettaDangerButton.danger))),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final repo = ref.read(wardrobeRepositoryProvider);
    final current = ref.read(itemDetailProvider(itemId)).valueOrNull;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.deleteItem(itemId);
      evictWardrobeImageCache(container,
          imageStoragePath: current?.imageStoragePath,
          thumbnailStoragePath: current?.thumbnailStoragePath,
          itemId: itemId);
      invalidateWardrobe(container);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('削除しました')));
      context.pop();
    } catch (e) {
      // 失敗時は画面を閉じない（エラー全文も出さない）。
      debugPrint('[item-detail] 削除失敗 type=${e.runtimeType}');
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
          const SnackBar(content: Text('削除できませんでした。通信状態を確認して、もう一度お試しください。')));
    }
  }
}

/// 読み込み中のスケルトン（真っ白にしない）。
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        AspectRatio(
          aspectRatio: 4 / 5,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ClosettaBrand.secondarySurface,
              borderRadius: BorderRadius.circular(22),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _bar(width: 180, height: 18),
        const SizedBox(height: 10),
        _bar(width: 110, height: 12),
        const SizedBox(height: 24),
        _bar(width: double.infinity, height: 72),
      ],
    );
  }

  Widget _bar({required double width, required double height}) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(8),
        ),
      );
}
