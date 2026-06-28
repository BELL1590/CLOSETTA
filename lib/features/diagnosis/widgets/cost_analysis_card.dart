import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/cost_analysis_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';

/// 金額・コスパ分析カード（§12）
class CostAnalysisCard extends StatelessWidget {
  final CostAnalysis analysis;
  final bool isPremium;
  const CostAnalysisCard({super.key, required this.analysis, this.isPremium = false});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('金額・コスパ分析'),
          Row(
            children: [
              _kpi('クローゼット総額', PriceUtils.yen(analysis.totalSpent)),
              _kpi('価格入力済み', '${analysis.pricedCount}点'),
              _kpi('着用済み', '${analysis.wornCount}点'),
            ],
          ),
          if (analysis.bestValueItem != null) ...[
            const Divider(height: 24),
            _line(
              'コスパが良い',
              analysis.bestValueItem!,
              '${PriceUtils.yen(analysis.bestValueItem!.costPerWear!.round())} / 回',
            ),
          ],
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

  Widget _line(String label, WardrobeItem item, String trailing) => Row(
        children: [
          Text('$label：', style: const TextStyle(color: AppColors.textSub)),
          Expanded(
              child: Text(item.itemName ?? item.mainCategory,
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
          Text(trailing, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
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
