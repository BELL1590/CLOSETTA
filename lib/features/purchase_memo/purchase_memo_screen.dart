import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/purchase_memo.dart';
import '../../data/repositories/ai_repository.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/section_card.dart';
import 'purchase_memo_form.dart';

/// 購入予定メモ一覧
final purchaseMemosProvider = FutureProvider<List<PurchaseMemo>>((ref) async {
  return ref.read(purchaseMemoRepositoryProvider).fetchMemos();
});

/// PurchaseMemoScreen（仕様書 6.13）+ 買い物前チェック（5.3）
class PurchaseMemoScreen extends ConsumerWidget {
  const PurchaseMemoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = AppConstants.purchaseMemoStatuses;
    return DefaultTabController(
      length: statuses.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('購入予定メモ'),
          bottom: TabBar(
            isScrollable: true,
            labelColor: AppColors.primaryDark,
            indicatorColor: AppColors.primary,
            tabs: statuses.values.map((s) => Tab(text: s)).toList(),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppColors.primary,
          onPressed: () async {
            // Free 月5件制限
            final count = await ref
                .read(purchaseMemoRepositoryProvider)
                .countThisMonth();
            final user = await ref.read(currentUserProvider.future);
            if (!context.mounted) return;
            if (user != null &&
                !user.isPremium &&
                count >= FreeLimits.purchaseMemoPerMonth) {
              context.push(AppRoutes.paywall,
                  extra: '無料プランの購入予定メモ（月${FreeLimits.purchaseMemoPerMonth}件）を使い切りました。');
              return;
            }
            if (context.mounted) {
              await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => const PurchaseMemoForm(),
              );
              ref.invalidate(purchaseMemosProvider);
            }
          },
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('追加', style: TextStyle(color: Colors.white)),
        ),
        body: TabBarView(
          children:
              statuses.keys.map((key) => _MemoList(status: key)).toList(),
        ),
      ),
    );
  }
}

class _MemoList extends ConsumerWidget {
  final String status;
  const _MemoList({required this.status});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(purchaseMemosProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, __) => Center(child: Text('読み込みに失敗しました\n$e')),
      data: (memos) {
        final filtered = memos.where((m) => m.status == status).toList();
        if (filtered.isEmpty) {
          return const Center(
            child: Text('このステータスのメモはありません',
                style: TextStyle(color: AppColors.textSub)),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: filtered.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) => _MemoCard(memo: filtered[i]),
        );
      },
    );
  }
}

class _MemoCard extends ConsumerStatefulWidget {
  final PurchaseMemo memo;
  const _MemoCard({required this.memo});

  @override
  ConsumerState<_MemoCard> createState() => _MemoCardState();
}

class _MemoCardState extends ConsumerState<_MemoCard> {
  bool _checking = false;
  Map<String, dynamic>? _checkResult;

  Future<void> _runCheck() async {
    setState(() => _checking = true);
    await AnalyticsService.log(AnalyticsEvents.shoppingCheckStarted);
    try {
      final res = await ref
          .read(aiRepositoryProvider)
          .shoppingCheck(widget.memo.id);
      await AnalyticsService.log(AnalyticsEvents.shoppingCheckCompleted);
      setState(() => _checkResult = res);
    } on LimitReachedException catch (e) {
      if (mounted) context.push(AppRoutes.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('チェックに失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.memo;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(m.itemName ?? '名称未設定',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              if (m.expectedPrice != null)
                Text('¥${m.expectedPrice}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDark)),
            ],
          ),
          if (m.brand != null || m.category != null)
            Text(
                [m.brand, m.category, m.color]
                    .where((e) => e != null && e.isNotEmpty)
                    .join(' / '),
                style: const TextStyle(color: AppColors.textSub, fontSize: 12)),
          if (m.wantReason != null && m.wantReason!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('欲しい理由: ${m.wantReason}',
                style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 12),

          // 買い物前チェック結果
          if (_checkResult != null) _checkResultView(_checkResult!),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _checking ? null : _runCheck,
                  icon: _checking
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.psychology_outlined, size: 18),
                  label: const Text('買い物前チェック'),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz),
                onSelected: (status) async {
                  await ref
                      .read(purchaseMemoRepositoryProvider)
                      .updateStatus(m.id, status);
                  ref.invalidate(purchaseMemosProvider);
                },
                itemBuilder: (_) => AppConstants.purchaseMemoStatuses.entries
                    .map((e) =>
                        PopupMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _checkResultView(Map<String, dynamic> r) {
    final level = r['recommendation_level']?.toString() ?? 'ok';
    final (label, color) = switch (level) {
      'hold' => ('保留がおすすめ', AppColors.warning),
      'skip' => ('見送りを検討', AppColors.warning),
      _ => ('検討OK', AppColors.success),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag, size: 16, color: color),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color)),
              const Spacer(),
              Text('類似度 ${r['similarity_score'] ?? 0}',
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSub)),
            ],
          ),
          const SizedBox(height: 6),
          Text(r['ai_comment']?.toString() ?? '',
              style: const TextStyle(fontSize: 13, height: 1.5)),
        ],
      ),
    );
  }
}
