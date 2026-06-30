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

/// PurchaseMemoScreen（Phase 5.21）
/// 診断タブの買い物機能は購入予定メモに一本化。
/// ステータスは1行固定セグメントで絞り込み、買い物前チェックはメモ内に統合。
class PurchaseMemoScreen extends ConsumerStatefulWidget {
  const PurchaseMemoScreen({super.key});

  @override
  ConsumerState<PurchaseMemoScreen> createState() => _PurchaseMemoScreenState();
}

class _PurchaseMemoScreenState extends ConsumerState<PurchaseMemoScreen> {
  String _status = PurchaseMemoStatus.keys.first; // 'considering'

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(purchaseMemosProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('購入予定メモ')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        onPressed: () => _onAdd(context),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('メモを追加', style: TextStyle(color: Colors.white)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ステータスの1行固定セグメント（横スクロール・2段折り返しなし）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: PurchaseMemoStatusSelector(
              selected: _status,
              onChanged: (s) => setState(() => _status = s),
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const AppLoading(),
              error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
              data: (memos) {
                final filtered =
                    memos.where((m) => m.status == _status).toList();
                if (filtered.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.note_alt_outlined,
                    title: 'このステータスのメモはありません',
                    message: '気になるアイテムをメモしておくと、買いすぎ防止に役立ちます。',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final m = filtered[i];
                    return PurchaseMemoCard(
                      memo: m,
                      onTap: () => _onEdit(context, m),
                      onStatusChange: (s) => _changeStatus(m.id, s),
                      onDelete: () => _confirmDelete(m),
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

  Future<void> _confirmDelete(PurchaseMemo memo) async {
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
