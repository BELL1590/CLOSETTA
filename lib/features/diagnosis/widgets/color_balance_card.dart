import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/closet_diagnosis_service.dart';
import '../../../shared/widgets/app_card.dart';

/// 色バランス分析カード（§11.2 color_balance／パーソナルカラーではない）
class ColorBalanceCard extends StatelessWidget {
  final ColorBalance balance;
  const ColorBalanceCard({super.key, required this.balance});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('色バランス分析'),
          if (balance.manyColors.isNotEmpty)
            _row('多い色',
                balance.manyColors.take(3).map((c) => c.color).join('、')),
          if (balance.recentlyWorn.isNotEmpty)
            _row('最近着ている色',
                balance.recentlyWorn.take(3).map((c) => c.color).join('、')),
          if (balance.fewColors.isNotEmpty)
            _row('眠っている色', balance.fewColors.take(3).join('、')),
          if (balance.overspendColor != null)
            _row('買いすぎ注意', balance.overspendColor!, warn: true),
          const Divider(height: 24),
          Text(balance.comment, style: const TextStyle(height: 1.6)),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool warn = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
                width: 110,
                child: Text(label,
                    style: const TextStyle(color: AppColors.textSub))),
            Expanded(
                child: Text(value,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: warn ? AppColors.warning : AppColors.textMain))),
          ],
        ),
      );
}
