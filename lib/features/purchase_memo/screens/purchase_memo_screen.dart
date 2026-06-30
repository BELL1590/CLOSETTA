import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading.dart';
import '../widgets/purchase_memo_card.dart';
import '../widgets/purchase_memo_status_selector.dart';

/// PurchaseMemoScreen（Phase 5.21 / 5.22）
/// 診断タブの買い物機能は購入予定メモに一本化。
/// ステータスは1行固定セグメントで絞り込み、複数選択・一括削除に対応。
class PurchaseMemoScreen extends ConsumerStatefulWidget {
  const PurchaseMemoScreen({super.key});

  @override
  ConsumerState<PurchaseMemoScreen> createState() => _PurchaseMemoScreenState();
}

class _PurchaseMemoScreenState extends ConsumerState<PurchaseMemoScreen> {
  String _status = PurchaseMemoStatus.keys.first; // 'considering'

  bool _selectionMode = false;
  bool _deleting = false;
  final Set<String> _selected = {};

  List<PurchaseMemo> _visible(List<PurchaseMemo> all) =>
      all.where((m) => m.status == _status).toList();

  void _onStatusChanged(String s) {
    setState(() {
      _status = s;
      // 絞り込みを変えたら選択は解除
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
    final all = async.valueOrNull ?? const <PurchaseMemo>[];
    final visible = _visible(all);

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
              backgroundColor: AppColors.primary,
              onPressed: () => _onAdd(context),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('メモを追加', style: TextStyle(color: Colors.white)),
            ),
      bottomNavigationBar: _selectionMode ? _deleteBar() : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ステータスの1行固定セグメント（横スクロール・2段折り返しなし）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: PurchaseMemoStatusSelector(
              selected: _status,
              onChanged: _onStatusChanged,
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const AppLoading(),
              error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
              data: (_) {
                if (visible.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.note_alt_outlined,
                    title: 'このステータスのメモはありません',
                    message: '気になるアイテムをメモしておくと、買いすぎ防止に役立ちます。',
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
                      onLongPress:
                          _selectionMode ? null : () => _enterSelection(m.id),
                      onStatusChange: (s) => _changeStatus(m.id, s),
                      onDelete: () => _confirmDeleteOne(m),
                    );
                  },
                );
              },
            ),
          ),
        ],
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
    final targets = all
        .where((m) => _selected.contains(m.id))
        .toList(growable: false);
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
