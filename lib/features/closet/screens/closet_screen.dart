import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';
import '../widgets/category_filter_bar.dart';
import '../widgets/wardrobe_item_card.dart';

/// ClosetScreen：カテゴリタブ + アイテム一覧 + 追加（30点制限）+ 複数選択/一括削除
class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({super.key});

  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  bool _selectionMode = false;
  bool _deleting = false;
  final Set<String> _selected = {};

  List<WardrobeItem> get _visibleItems =>
      ref.read(closetItemsProvider).valueOrNull ?? const [];

  void _enterSelection([String? itemId]) {
    setState(() {
      _selectionMode = true;
      if (itemId != null) _selected.add(itemId);
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selected.clear();
    });
  }

  void _toggle(String itemId) {
    setState(() {
      if (_selected.contains(itemId)) {
        _selected.remove(itemId);
      } else {
        _selected.add(itemId);
      }
    });
  }

  void _selectAllVisible() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_visibleItems.map((e) => e.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(closetItemsProvider);
    final selectedCategory = ref.watch(selectedCategoryProvider);

    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _deleting ? null : _exitSelection,
                tooltip: 'キャンセル',
              ),
              title: Text('${_selected.length}件選択中'),
              actions: [
                TextButton(
                  onPressed: _deleting ? null : _selectAllVisible,
                  child: const Text('全選択'),
                ),
              ],
            )
          : AppBar(
              title: const Text('クローゼット'),
              actions: [
                itemsAsync.maybeWhen(
                  data: (items) => items.isEmpty
                      ? const SizedBox.shrink()
                      : TextButton(
                          onPressed: () => _enterSelection(),
                          child: const Text('選択'),
                        ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: CategoryFilterBar(
                  selected: selectedCategory,
                  onSelected: (v) =>
                      ref.read(selectedCategoryProvider.notifier).state = v,
                ),
              ),
            ),
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('追加', style: TextStyle(color: Colors.white)),
            ),
      bottomNavigationBar: _selectionMode ? _deleteBar() : null,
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
                onPressed: () => _onAdd(context),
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
            itemBuilder: (_, i) {
              final item = items[i];
              return WardrobeItemCard(
                item: item,
                selectionMode: _selectionMode,
                selected: _selected.contains(item.id),
                onTap: () {
                  if (_selectionMode) {
                    _toggle(item.id);
                  } else {
                    context.push(RouteNames.itemDetail, extra: item.id);
                  }
                },
                onLongPress:
                    _selectionMode ? null : () => _enterSelection(item.id),
              );
            },
          );
        },
      ),
    );
  }

  Widget _deleteBar() {
    final count = _selected.length;
    final enabled = count > 0 && !_deleting;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: ElevatedButton.icon(
          onPressed: enabled ? _onBulkDelete : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.warning,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
          ),
          icon: _deleting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.delete_outline),
          label: Text(_deleting ? '削除中...' : '削除（$count）'),
        ),
      ),
    );
  }

  Future<void> _onBulkDelete() async {
    final count = _selected.length;
    if (count == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('選択した$count件を削除しますか？'),
        content: const Text('この操作は元に戻せません。画像もStorageから削除されます。'),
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
    if (ok != true || !mounted) return;

    // キャッシュ破棄に使うため、削除前に対象アイテムを保持
    final targets = _visibleItems
        .where((e) => _selected.contains(e.id))
        .toList(growable: false);
    final ids = targets.map((e) => e.id).toList(growable: false);

    setState(() => _deleting = true);
    try {
      final result =
          await ref.read(wardrobeRepositoryProvider).bulkDeleteItems(ids);

      // signed URL / 画像バイト / 一時プレビューのキャッシュを破棄
      for (final t in targets) {
        evictWardrobeImageCache(ref,
            imageStoragePath: t.imageStoragePath,
            thumbnailStoragePath: t.thumbnailStoragePath,
            itemId: t.id);
      }
      invalidateWardrobe(ref);

      if (!mounted) return;
      _exitSelection();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${result.deletedCount}件を削除しました')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('削除できませんでした。通信状態を確認してもう一度お試しください。')),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _onAdd(BuildContext context) async {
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
