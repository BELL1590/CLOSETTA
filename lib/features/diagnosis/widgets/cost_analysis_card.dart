import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../domain/services/cost_analysis_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';

/// 金額分析カード（§12）。着用単価はv1で一般ユーザーに表示しない（UI-7D 補正2）。
class CostAnalysisCard extends StatelessWidget {
  final CostAnalysis analysis;
  final bool isPremium;
  const CostAnalysisCard(
      {super.key, required this.analysis, this.isPremium = false});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('金額分析'),
          Row(
            children: [
              _kpi('クローゼット総額', PriceUtils.yen(analysis.totalSpent)),
              _kpi('価格入力済み', '${analysis.pricedCount}点'),
              _kpi('着用済み', '${analysis.wornCount}点'),
            ],
          ),
          // v1では着用単価（コスパ＝購入金額÷着用回数）を一般ユーザーに表示しない
          // （UI-7D 補正2）。総額・高額未着用などの金額情報は維持する。
          if (analysis.expensiveUnworn.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('高額だが未着用：${analysis.expensiveUnworn.length}点',
                style: const TextStyle(color: AppColors.warning, fontSize: 13)),
          ],
          const Divider(height: 24),
          // Premium 詳細（カテゴリ/ブランド別）
          Row(
            children: [
              const Text('カテゴリ別・ブランド別の詳細',
                  style: TextStyle(fontSize: 13, color: AppColors.textSub)),
              const SizedBox(width: 6),
              if (!isPremium) const PremiumBadge(),
            ],
          ),
          if (isPremium) ...[
            const SizedBox(height: 8),
            ...analysis.byCategory.entries
                .take(5)
                .map((e) => _kv(e.key, PriceUtils.yen(e.value))),
          ],
        ],
      ),
    );
  }

  Widget _kpi(String label, String value) => Expanded(
        child: Column(
          children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text(label,
                style: const TextStyle(fontSize: 10, color: AppColors.textSub)),
          ],
        ),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(child: Text(k)),
            Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
