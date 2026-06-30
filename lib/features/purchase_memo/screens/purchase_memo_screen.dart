import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/category_constants.dart';
import '../../../core/constants/plan_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading.dart';

/// PurchaseMemoScreen：ステータス選択（Wrap）+ 買い物前チェック
/// Phase 5.20：横スクロールのタブをやめ、Wrap の ChoiceChip で1画面内に収める。
class PurchaseMemoScreen extends ConsumerStatefulWidget {
  const PurchaseMemoScreen({super.key});

  @override
  ConsumerState<PurchaseMemoScreen> createState() => _PurchaseMemoScreenState();
}

class _PurchaseMemoScreenState extends ConsumerState<PurchaseMemoScreen> {
  String _status = PurchaseMemoStatus.keys.first; // 'considering'

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('購入予定メモ')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        onPressed: () => _onAdd(context, ref),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('追加', style: TextStyle(color: Colors.white)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ステータス選択：横スクロールせず Wrap で自然に折り返す（左寄せ）。
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in PurchaseMemoStatus.labels.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _status == e.key,
                      onSelected: (_) => setState(() => _status = e.key),
                      labelPadding:
                          const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize:
                          MaterialTapTargetSize.shrinkWrap,
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _MemoList(status: _status)),
        ],
      ),
    );
  }

  Future<void> _onAdd(BuildContext context, WidgetRef ref) async {
    final count =
        await ref.read(purchaseMemoRepositoryProvider).countThisMonth();
    final user = await ref.read(currentProfileProvider.future);
    final limit = ref.read(billingLimitServiceProvider);
    if (!context.mounted) return;
    if (limit.isPurchaseMemoLimitReached(user, count)) {
      context.push(RouteNames.paywall, extra: limit.purchaseMemoLimitMessage);
      return;
    }
    await context.push(RouteNames.purchaseMemoForm);
    ref.invalidate(purchaseMemosProvider);
  }
}

class _MemoList extends ConsumerWidget {
  final String status;
  const _MemoList({required this.status});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(purchaseMemosProvider);
    return async.when(
      loading: () => const AppLoading(),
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
  ShoppingCheckResult? _result;

  Future<void> _runCheck() async {
    setState(() => _checking = true);
    final analytics = ref.read(analyticsServiceProvider);
    analytics.log(AppEvents.shoppingCheckStarted);
    try {
      final res =
          await ref.read(aiRepositoryProvider).shoppingCheck(widget.memo.id);
      analytics.log(AppEvents.shoppingCheckCompleted);
      setState(() => _result = res);
    } on LimitReachedError catch (e) {
      if (mounted) context.push(RouteNames.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('チェックに失敗しました: ${humanizeError(e)}')));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.memo;
    return AppCard(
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
                Text(PriceUtils.yen(m.expectedPrice),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryDark)),
            ],
          ),
          if (m.brand != null || m.category != null || m.color != null)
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
          if (_result != null) _checkView(_result!),
          if (m.status == 'purchased') ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => context.push(RouteNames.itemForm, extra: {
                  'prefill': WardrobeItem(
                    id: '',
                    userId: '',
                    itemName: m.itemName,
                    mainCategory: (m.category != null &&
                            CategoryConstants.mainCategories.contains(m.category))
                        ? m.category!
                        : CategoryConstants.mainCategories.first,
                    color: m.color,
                    brand: m.brand,
                    purchasePrice: m.expectedPrice,
                    purchaseStoreMemo: m.purchasePlaceMemo,
                    memo: m.memo,
                  ),
                }),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('クローゼットに追加する'),
              ),
            ),
            const SizedBox(height: 8),
          ],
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
                itemBuilder: (_) => PurchaseMemoStatus.labels.entries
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

  Widget _checkView(ShoppingCheckResult r) {
    final (label, color) = switch (r.recommendationLevel) {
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
              Text('類似度 ${r.similarityScore}',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.textSub)),
            ],
          ),
          const SizedBox(height: 6),
          Text(r.aiComment, style: const TextStyle(fontSize: 13, height: 1.5)),
        ],
      ),
    );
  }
}
