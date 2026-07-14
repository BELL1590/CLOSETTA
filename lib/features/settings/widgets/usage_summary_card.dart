import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/usage_summary.dart';
import '../../../shared/widgets/app_card.dart';

/// 使用状況カード（Phase 5.17）。登録アイテム数・プラン・注意文（画像容量は非表示）。
class UsageSummaryCard extends ConsumerWidget {
  const UsageSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(usageSummaryProvider);
    return async.when(
      loading: () => const AppCard(
        child: SizedBox(
          height: 80,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (_, __) => const AppCard(
        child: Row(
          children: [
            Icon(Icons.error_outline, color: AppColors.textSub),
            SizedBox(width: 12),
            Expanded(child: Text('使用状況を取得できませんでした')),
          ],
        ),
      ),
      data: (s) => _UsageContent(summary: s),
    );
  }
}

class _UsageContent extends ConsumerWidget {
  final UsageSummary summary;
  const _UsageContent({required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.read(usageLimitServiceProvider);
    final rate = summary.itemUsageRate;
    final Color accent = rate >= 1.0
        ? AppColors.warning
        : (rate >= 0.95
            ? AppColors.warning
            : (rate >= 0.8 ? AppColors.accent : AppColors.primaryDark));

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('使用状況',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),

          _row('アイテム登録数', '${summary.itemCount} / ${summary.maxItems}点',
              summary.itemUsageRate),
          const SizedBox(height: 6),
          // Hotfix: AI入力補助は累計回数ではなく登録枠に連動する。
          const Text('AI入力補助は登録枠内で利用できます',
              style: TextStyle(color: AppColors.textSub, fontSize: 12)),
          const SizedBox(height: 12),

          // Phase 5.21：購入予定メモ数（画像容量は表示しない）
          _row('購入予定メモ', svc.purchaseMemoLabel(summary),
              summary.memoUsageRate),
          const SizedBox(height: 12),

          Row(
            children: [
              const Text('プラン',
                  style: TextStyle(color: AppColors.textSub, fontSize: 13)),
              const Spacer(),
              Text(summary.isPremium ? 'プレミアム' : '無料プラン',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(svc.statusMessage(summary),
                style: TextStyle(
                    fontSize: 13, height: 1.5, color: accent)),
          ),
          if (!summary.isPremium) ...[
            const SizedBox(height: 8),
            const Text('プレミアム機能は準備中です',
                style: TextStyle(color: AppColors.textSub, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value, double rate) {
    final clamped = rate.clamp(0.0, 1.0);
    final Color barColor = rate >= 1.0
        ? AppColors.warning
        : (rate >= 0.8 ? AppColors.accent : AppColors.primary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textSub, fontSize: 13)),
            ),
            const SizedBox(width: 8),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 8,
            backgroundColor: AppColors.border,
            color: barColor,
          ),
        ),
      ],
    );
  }
}
