import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/usage_summary.dart';
import '../../../shared/widgets/app_card.dart';
import '../../item_form/widgets/item_form_parts.dart';

/// 使用状況カード（Phase 5.17 / 固定ブランド化は Phase UI-7 §29）。
/// 登録アイテム数・購入予定メモ数・プラン・注意文（画像容量は非表示）。
class UsageSummaryCard extends ConsumerWidget {
  const UsageSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(usageSummaryProvider);
    return async.when(
      loading: () => const AppCard(
        child: SizedBox(
          height: 80,
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: ClosettaBrand.primary),
            ),
          ),
        ),
      ),
      error: (_, __) => const AppCard(
        child: Row(
          children: [
            Icon(Icons.error_outline, color: ClosettaBrand.textSecondary),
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

  /// 使用率に応じた強調色（100%＝危険 / 80%以上＝注意 / それ未満＝ブランド）。
  static Color accentFor(double rate) {
    if (rate >= 0.95) return ClosettaDangerButton.danger;
    if (rate >= 0.8) return ClosettaBrand.weatherAccent;
    return ClosettaBrand.primary;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.read(usageLimitServiceProvider);
    final accent = accentFor(summary.itemUsageRate);

    return AppCard(
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('使用状況',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary)),
          const SizedBox(height: 12),

          _row('アイテム登録数', '${summary.itemCount} / ${summary.maxItems}点',
              summary.itemUsageRate),
          const SizedBox(height: 6),
          // Hotfix: AI入力補助は累計回数ではなく登録枠に連動する。
          const Text('AI入力補助は登録枠内で利用できます',
              style:
                  TextStyle(color: ClosettaBrand.textSecondary, fontSize: 12)),
          const SizedBox(height: 12),

          // Phase 5.21：購入予定メモ数（画像容量は表示しない）
          _row('購入予定メモ', svc.purchaseMemoLabel(summary), summary.memoUsageRate),
          const SizedBox(height: 12),

          Row(
            children: [
              const Text('プラン',
                  style: TextStyle(
                      color: ClosettaBrand.textSecondary, fontSize: 13)),
              const Spacer(),
              Text(summary.isPremium ? 'プレミアム' : '無料プラン',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ClosettaBrand.primarySoft,
              borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
            ),
            child: Text(svc.statusMessage(summary),
                style: TextStyle(fontSize: 13, height: 1.5, color: accent)),
          ),
          if (!summary.isPremium) ...[
            const SizedBox(height: 8),
            const Text('プレミアム機能は準備中です',
                style: TextStyle(
                    color: ClosettaBrand.textSecondary, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value, double rate) {
    final clamped = rate.clamp(0.0, 1.0);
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
                      color: ClosettaBrand.textSecondary, fontSize: 13)),
            ),
            const SizedBox(width: 8),
            Text(value,
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 8,
            backgroundColor: ClosettaBrand.secondarySurface,
            color: accentFor(rate),
          ),
        ),
      ],
    );
  }
}
