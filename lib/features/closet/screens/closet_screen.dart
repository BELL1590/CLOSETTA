import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../data/models/usage_limits.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';
import '../closet_filter_logic.dart';
import '../widgets/closet_filter_bar.dart';
import '../widgets/closet_search_bar.dart';
import '../widgets/rose_wardrobe_card.dart';
import '../widgets/wardrobe_item_card.dart';

/// ClosetScreen（Phase 5.19 / UI-3）
/// 検索 + カテゴリ/サブカテゴリ/シーズンフィルター + 並び替え + 複数選択/一括削除。
/// フィルターはすべてローカル（全件取得 → 画面内Stateで絞り込み）。
/// 30件制限は「全登録数」ベース（フィルター結果件数ではない）。
/// CLOSETTA Rose 選択時は RoseClosetView（同ロジック・別レイアウト）を表示。
class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({super.key});

  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

/// クローゼット画面の共有ロジック（Phase UI-3）。
/// 既存ビューと Rose ビューで検索・フィルター・選択・削除・追加を共有し、
/// ロジックの二重実装を避ける（レイアウトだけを各 State の build で変える）。
mixin _ClosetViewLogic<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  // --- 検索・フィルター・並び替え（画面内State・永続化なし） ---
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory; // null = すべて
  String? _selectedSubcategory; // null = すべて
  String _selectedSeason = kClosetSeasonAll;
  ClosetSort _selectedSort = ClosetSort.newest;

  // --- 複数選択・一括削除 ---
  bool _selectionMode = false;
  bool _deleting = false;
  final Set<String> _selected = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<WardrobeItem> get _allItems =>
      ref.read(allItemsProvider).valueOrNull ?? const [];

  /// 現在のフィルター・並び替えを適用した「表示中」アイテム。
  List<WardrobeItem> _visible(List<WardrobeItem> all) => applyClosetFilters(
        items: all,
        query: _searchQuery,
        category: _selectedCategory,
        subcategory: _selectedSubcategory,
        season: _selectedSeason,
        sort: _selectedSort,
      );

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _selectedCategory != null ||
      _selectedSubcategory != null ||
      _selectedSeason != kClosetSeasonAll ||
      _selectedSort != ClosetSort.newest;

  /// 検索条件を変えるときは選択状態を解除する（§9）。
  void _onFilterChanged(VoidCallback apply) {
    setState(() {
      apply();
      _selected.clear();
      _selectionMode = false;
    });
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedCategory = null;
      _selectedSubcategory = null;
      _selectedSeason = kClosetSeasonAll;
      _selectedSort = ClosetSort.newest;
      _selected.clear();
      _selectionMode = false;
    });
  }

  // --- 選択モード ---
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
        ..addAll(_visible(_allItems).map((e) => e.id));
    });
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
    // await 前に依存を退避（container は root スコープなので dispose 後も安全）
    final repo = ref.read(wardrobeRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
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

    // キャッシュ破棄に使うため、削除前に対象アイテムを保持（フィルター中でも可）
    final targets = _visible(_allItems)
        .where((e) => _selected.contains(e.id))
        .toList(growable: false);
    final ids = targets.map((e) => e.id).toList(growable: false);

    setState(() => _deleting = true);
    try {
      final result = await repo.bulkDeleteItems(ids);

      // signed URL / 画像バイト / 一時プレビューのキャッシュを破棄
      // （container 経由なので画面 dispose 後も安全に実行できる）
      for (final t in targets) {
        evictWardrobeImageCache(container,
            imageStoragePath: t.imageStoragePath,
            thumbnailStoragePath: t.thumbnailStoragePath,
            itemId: t.id);
      }
      invalidateWardrobe(container);

      if (!mounted) return;
      _exitSelection();
      messenger.showSnackBar(
        SnackBar(content: Text('${result.deletedCount}件を削除しました')),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
            content: Text('削除できませんでした。通信状態を確認してもう一度お試しください。')),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _onAdd(BuildContext context) async {
    // await 前に依存を退避（await 後は ref を触らない）
    final limitSvc = ref.read(usageLimitServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    // 上限判定は UsageLimitService に一本化（Phase 5.28）。
    // 30件制限は「全登録数」で判定する（フィルター結果件数ではない・§11）。
    final summary = await container.read(usageSummaryProvider.future);
    if (!context.mounted) return;
    final reason = limitSvc.blockedReasonForNewItem(summary);
    if (reason != null) {
      context.push(RouteNames.paywall, extra: reason);
      return;
    }
    await context.push(RouteNames.itemForm);
    invalidateWardrobe(container);
  }
}

class _ClosetScreenState extends ConsumerState<ClosetScreen>
    with _ClosetViewLogic {
  @override
  Widget build(BuildContext context) {
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-3）。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return const RoseClosetView();
    }
    final itemsAsync = ref.watch(allItemsProvider);
    final tokens = ref.watch(designTokensProvider);
    final colors = ref.watch(colorTokensProvider);
    final all = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final visible = _visible(all);

    return Scaffold(
      backgroundColor: colors.background,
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
                if (all.isNotEmpty)
                  TextButton(
                    onPressed: () => _enterSelection(),
                    child: const Text('選択'),
                  ),
              ],
            ),
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              backgroundColor: colors.primary,
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('追加', style: TextStyle(color: Colors.white)),
            ),
      bottomNavigationBar: _selectionMode ? _deleteBar() : null,
      body: Column(
        children: [
          // 検索バー
          Padding(
            padding: EdgeInsets.fromLTRB(tokens.screenPadding, 8,
                tokens.screenPadding, 4),
            child: ClosetSearchBar(
              controller: _searchController,
              onChanged: (q) => _onFilterChanged(() => _searchQuery = q),
            ),
          ),
          // カテゴリ / サブカテゴリ / シーズン / 並び替え（プルダウン）
          ClosetFilterBar(
            selectedCategory: _selectedCategory,
            selectedSubcategory: _selectedSubcategory,
            selectedSeason: _selectedSeason,
            selectedSort: _selectedSort,
            onCategory: (c) => _onFilterChanged(() {
              _selectedCategory = c;
              _selectedSubcategory = null; // カテゴリ変更でサブカテゴリをリセット
            }),
            onSubcategory: (s) =>
                _onFilterChanged(() => _selectedSubcategory = s),
            onSeason: (s) => _onFilterChanged(() => _selectedSeason = s),
            onSort: (s) => _onFilterChanged(() => _selectedSort = s),
          ),
          // 件数 + 条件クリア
          _toolbar(all.length, visible.length),
          const Divider(height: 1),
          Expanded(child: _content(itemsAsync, all, visible)),
        ],
      ),
    );
  }

  Widget _toolbar(int total, int shown) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
      child: Row(
        children: [
          if (_hasActiveFilters)
            Text('$total件中 $shown件を表示',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textSub))
          else
            Text('$total件',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const Spacer(),
          if (_hasActiveFilters)
            TextButton(
              onPressed: _clearFilters,
              child: const Text('条件をクリア'),
            ),
        ],
      ),
    );
  }

  Widget _content(
    AsyncValue<List<WardrobeItem>> itemsAsync,
    List<WardrobeItem> all,
    List<WardrobeItem> visible,
  ) {
    return itemsAsync.when(
      loading: () => const AppLoading(),
      error: (e, _) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (_) {
        // 登録0件
        if (all.isEmpty) {
          return AppEmptyState(
            icon: Icons.checkroom,
            title: 'まだアイテムが登録されていません',
            message: 'まずはよく着るアイテムを登録してみましょう。',
            action: ElevatedButton.icon(
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add),
              label: const Text('アイテムを登録する'),
            ),
          );
        }
        // 検索・フィルター結果0件
        if (visible.isEmpty) {
          return AppEmptyState(
            icon: Icons.search_off,
            title: '条件に合うアイテムが見つかりません',
            message: '条件を変えて検索してみてください',
            action: TextButton(
              onPressed: _clearFilters,
              child: const Text('条件をクリア'),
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
          itemCount: visible.length,
          itemBuilder: (_, i) {
            final item = visible[i];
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
    );
  }
}

/// CLOSETTA Rose 専用クローゼット（Phase UI-3）。
/// 検索・フィルター・選択・削除・追加は _ClosetViewLogic を共有し、
/// レイアウト（サマリー/カード/空状態/FAB）だけ Rose デザインにする。
class RoseClosetView extends ConsumerStatefulWidget {
  const RoseClosetView({super.key});

  @override
  ConsumerState<RoseClosetView> createState() => _RoseClosetViewState();
}

class _RoseClosetViewState extends ConsumerState<RoseClosetView>
    with _ClosetViewLogic {
  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(allItemsProvider);
    final colors = ref.watch(colorTokensProvider);
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final all = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final visible = _visible(all);
    final isPremium = profile?.isPremium ?? false;
    final limits = isPremium ? UsageLimits.premium : UsageLimits.free;
    final remaining = limits.maxItems - all.length;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: _selectionMode
          ? AppBar(
              title: Text('${_selected.length}件選択中'),
              actions: [
                TextButton(
                  onPressed: _deleting ? null : _selectAllVisible,
                  child: const Text('全選択'),
                ),
                TextButton(
                  onPressed: _deleting ? null : _exitSelection,
                  child: const Text('キャンセル'),
                ),
              ],
            )
          : AppBar(
              title: const Text('クローゼット'),
              actions: [
                if (all.isNotEmpty)
                  TextButton(
                    onPressed: () => _enterSelection(),
                    child: const Text('選択'),
                  ),
              ],
            ),
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              backgroundColor: colors.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add, color: Colors.white),
              label:
                  const Text('服を追加', style: TextStyle(color: Colors.white)),
            ),
      bottomNavigationBar: _selectionMode ? _deleteBar() : null,
      body: Column(
        children: [
          // 登録数サマリー（上限 30 / 1000 は既存仕様のまま）
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('あなたのクローゼット',
                          style: TextStyle(
                              fontSize: 13, color: colors.textSubtle)),
                      Text('${all.length} / ${limits.maxItems} 点',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: colors.textMain)),
                    ],
                  ),
                ),
                // Free で上限が近いときだけ控えめに補助表示
                if (!isPremium && remaining > 0 && remaining <= 3)
                  Text('あと$remaining点登録できます',
                      style:
                          TextStyle(fontSize: 11, color: colors.textSubtle)),
              ],
            ),
          ),
          // 検索バー（検索対象は既存のまま）
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: ClosetSearchBar(
              controller: _searchController,
              onChanged: (q) => _onFilterChanged(() => _searchQuery = q),
            ),
          ),
          // フィルタ（既存プルダウン再利用・サブカテゴリはカテゴリ選択時のみ）
          ClosetFilterBar(
            selectedCategory: _selectedCategory,
            selectedSubcategory: _selectedSubcategory,
            selectedSeason: _selectedSeason,
            selectedSort: _selectedSort,
            onCategory: (c) => _onFilterChanged(() {
              _selectedCategory = c;
              _selectedSubcategory = null;
            }),
            onSubcategory: (s) =>
                _onFilterChanged(() => _selectedSubcategory = s),
            onSeason: (s) => _onFilterChanged(() => _selectedSeason = s),
            onSort: (s) => _onFilterChanged(() => _selectedSort = s),
          ),
          if (_hasActiveFilters)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  Text('${all.length}件中 ${visible.length}件を表示',
                      style:
                          TextStyle(fontSize: 12, color: colors.textSubtle)),
                  const Spacer(),
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text('条件をクリア'),
                  ),
                ],
              ),
            ),
          Expanded(child: _roseContent(itemsAsync, all, visible)),
        ],
      ),
    );
  }

  Widget _roseContent(
    AsyncValue<List<WardrobeItem>> itemsAsync,
    List<WardrobeItem> all,
    List<WardrobeItem> visible,
  ) {
    return itemsAsync.when(
      loading: () => const AppLoading(),
      error: (e, _) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (_) {
        // 登録0件（検索0件とは別表示）
        if (all.isEmpty) {
          return AppEmptyState(
            icon: Icons.checkroom,
            title: 'まだアイテムがありません',
            message: 'お気に入りの服を登録して、AIコーデを始めましょう',
            action: ElevatedButton.icon(
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add),
              label: const Text('最初のアイテムを登録'),
            ),
          );
        }
        // 検索・フィルター結果0件
        if (visible.isEmpty) {
          return AppEmptyState(
            icon: Icons.search_off,
            title: '条件に合うアイテムが見つかりません',
            message: '検索や絞り込み条件を変更してみてください',
            action: TextButton(
              onPressed: _clearFilters,
              child: const Text('条件をクリア'),
            ),
          );
        }
        // 画面幅で列数を切替（〜399:2 / 400〜599:3 / 600〜:4）
        return LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final columns = w >= 600 ? 4 : (w >= 400 ? 3 : 2);
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.62,
              ),
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final item = visible[i];
                return RoseWardrobeCard(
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
        );
      },
    );
  }
}
