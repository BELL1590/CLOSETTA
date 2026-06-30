import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';
import '../purchase_memo_filter_logic.dart';
import '../widgets/purchase_memo_card.dart';
import '../widgets/purchase_memo_filter_bar.dart';
import '../widgets/purchase_memo_search_bar.dart';

/// PurchaseMemoScreen（Phase 5.21〜5.23）
/// 検索 + ステータス/カテゴリ/サブカテゴリ/優先度/チェック フィルター + 並び替え +
/// 複数選択 + 一括削除。フィルターはすべてローカル（全件取得 → 画面内Stateで絞り込み）。
class PurchaseMemoScreen extends ConsumerStatefulWidget {
  const PurchaseMemoScreen({super.key});

  @override
  ConsumerState<PurchaseMemoScreen> createState() => _PurchaseMemoScreenState();
}

class _PurchaseMemoScreenState extends ConsumerState<PurchaseMemoScreen> {
  // --- 検索・フィルター・並び替え（画面内State・永続化なし） ---
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _statusFilter; // null = すべて
  String? _category; // null = すべて
  String? _subcategory; // null = すべて
  String? _priority; // null=すべて / kMemoPriorityUnset=未設定 / low/mid/high
  PurchaseMemoCheckFilter _check = PurchaseMemoCheckFilter.all;
  PurchaseMemoSort _sort = PurchaseMemoSort.newest;

  // --- 複数選択・一括削除 ---
  bool _selectionMode = false;
  bool _deleting = false;
  final Set<String> _selected = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PurchaseMemo> _visible(List<PurchaseMemo> all) => applyMemoFilters(
        items: all,
        query: _query,
        status: _statusFilter,
        category: _category,
        subcategory: _subcategory,
        priority: _priority,
        check: _check,
        sort: _sort,
      );

  bool get _hasActiveFilters =>
      _query.trim().isNotEmpty ||
      _statusFilter != null ||
      _category != null ||
      _subcategory != null ||
      _priority != null ||
      _check != PurchaseMemoCheckFilter.all ||
      _sort != PurchaseMemoSort.newest;

  /// 検索条件を変えるときは選択状態を解除する（§10）。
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
      _query = '';
      _statusFilter = null;
      _category = null;
      _subcategory = null;
      _priority = null;
      _check = PurchaseMemoCheckFilter.all;
      _sort = PurchaseMemoSort.newest;
      _selected.clear();
      _selectionMode = false;
    });
  }

  void _enterSelection([String? id]) {
    setState(() {
      _selectionMode = true;
      if (id != null) _selected.add(id);
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selected.clear();
    });
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  void _selectAllVisible(List<PurchaseMemo> visible) {
    setState(() {
      _selected
        ..clear()
        ..addAll(visible.map((m) => m.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(purchaseMemosProvider);
    final tokens = ref.watch(designTokensProvider);
    final colors = ref.watch(colorTokensProvider);
    final all = async.valueOrNull ?? const <PurchaseMemo>[];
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
                  onPressed:
                      _deleting ? null : () => _selectAllVisible(visible),
                  child: const Text('全選択'),
                ),
              ],
            )
          : AppBar(
              title: const Text('購入予定メモ'),
              actions: [
                if (visible.isNotEmpty)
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
              label: const Text('メモを追加', style: TextStyle(color: Colors.white)),
            ),
      bottomNavigationBar: _selectionMode ? _deleteBar() : null,
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                tokens.screenPadding, 8, tokens.screenPadding, 4),
            child: PurchaseMemoSearchBar(
              controller: _searchController,
              onChanged: (q) => _onFilterChanged(() => _query = q),
            ),
          ),
          PurchaseMemoFilterBar(
            status: _statusFilter,
            category: _category,
            subcategory: _subcategory,
            priority: _priority,
            check: _check,
            sort: _sort,
            onStatus: (v) => _onFilterChanged(() => _statusFilter = v),
            onCategory: (v) => _onFilterChanged(() {
              _category = v;
              _subcategory = null; // カテゴリ変更でサブカテゴリをリセット
            }),
            onSubcategory: (v) => _onFilterChanged(() => _subcategory = v),
            onPriority: (v) => _onFilterChanged(() => _priority = v),
            onCheck: (v) => _onFilterChanged(() => _check = v),
            onSort: (v) => _onFilterChanged(() => _sort = v),
          ),
          _toolbar(all.length, visible.length),
          const Divider(height: 1),
          Expanded(child: _content(async, all, visible)),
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
                style: const TextStyle(fontSize: 12, color: AppColors.textSub))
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
    AsyncValue<List<PurchaseMemo>> async,
    List<PurchaseMemo> all,
    List<PurchaseMemo> visible,
  ) {
    return async.when(
      loading: () => const AppLoading(),
      error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (_) {
        if (all.isEmpty) {
          return const AppEmptyState(
            icon: Icons.note_alt_outlined,
            title: 'まだ購入予定のアイテムはありません',
            message: '気になるアイテムをメモしておくと、買いすぎ防止に役立ちます。',
          );
        }
        if (visible.isEmpty) {
          return AppEmptyState(
            icon: Icons.search_off,
            title: '条件に合うメモが見つかりません',
            message: '条件を変えて検索してみてください',
            action: TextButton(
              onPressed: _clearFilters,
              child: const Text('条件をクリア'),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          itemCount: visible.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final m = visible[i];
            return PurchaseMemoCard(
              memo: m,
              selectionMode: _selectionMode,
              selected: _selected.contains(m.id),
              onTap: () {
                if (_selectionMode) {
                  _toggle(m.id);
                } else {
                  _onEdit(context, m);
                }
              },
              onLongPress: _selectionMode ? null : () => _enterSelection(m.id),
              onStatusChange: (s) => _changeStatus(m.id, s),
              onDelete: () => _confirmDeleteOne(m),
            );
          },
        );
      },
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
        title: Text('選択した$count件の購入予定メモを削除しますか？'),
        content: const Text('この操作は取り消せません。画像もStorageから削除されます。'),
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

    final all = ref.read(purchaseMemosProvider).valueOrNull ?? const [];
    final targets =
        all.where((m) => _selected.contains(m.id)).toList(growable: false);
    final ids = targets.map((m) => m.id).toList(growable: false);

    setState(() => _deleting = true);
    try {
      final deleted =
          await ref.read(purchaseMemoRepositoryProvider).bulkDeleteMemos(ids);
      for (final t in targets) {
        evictMemoImageCache(ref,
            imageStoragePath: t.imageStoragePath,
            thumbnailStoragePath: t.thumbnailStoragePath);
      }
      invalidatePurchaseMemos(ref);
      if (!mounted) return;
      _exitSelection();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$deleted件を削除しました')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('削除できませんでした。通信状態を確認してもう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _onAdd(BuildContext context) async {
    // 件数制限（Free 20 / Premium 200）。全登録数で判定し、編集は止めない。
    final summary = await ref.read(usageSummaryProvider.future);
    final svc = ref.read(usageLimitServiceProvider);
    if (!context.mounted) return;
    final reason = svc.blockedReasonForNewMemo(summary);
    if (reason != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(reason)));
      return;
    }
    await context.push(RouteNames.purchaseMemoForm);
    invalidatePurchaseMemos(ref);
  }

  Future<void> _onEdit(BuildContext context, PurchaseMemo memo) async {
    await context.push(RouteNames.purchaseMemoForm, extra: {'memo': memo});
    invalidatePurchaseMemos(ref);
  }

  Future<void> _changeStatus(String id, String status) async {
    await ref.read(purchaseMemoRepositoryProvider).updateStatus(id, status);
    invalidatePurchaseMemos(ref);
  }

  Future<void> _confirmDeleteOne(PurchaseMemo memo) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('このメモを削除しますか？'),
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
    try {
      await ref.read(purchaseMemoRepositoryProvider).deleteMemo(memo.id);
      evictMemoImageCache(ref,
          imageStoragePath: memo.imageStoragePath,
          thumbnailStoragePath: memo.thumbnailStoragePath);
      invalidatePurchaseMemos(ref);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('メモを削除しました')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('削除できませんでした。通信状態を確認してもう一度お試しください。')));
      }
    }
  }
}
