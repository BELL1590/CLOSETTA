import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/closet_diagnosis_service.dart';
import '../../../shared/widgets/app_card.dart';

/// 簡易クローゼット診断の結果カード（§11.2 simple_closet）
class DiagnosisResultCard extends StatelessWidget {
  final SimpleClosetDiagnosis diag;
  final String comment;
  const DiagnosisResultCard({super.key, required this.diag, required this.comment});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('簡易クローゼット診断'),
          _row('登録アイテム数', '${diag.itemCount}点'),
          _row('小物登録数', '${diag.accessoryCount}点'),
          _row('着ていない服', '${diag.unwornCount}点'),
          if (diag.topCategories.isNotEmpty)
            _row('多いカテゴリ',
                diag.topCategories.take(3).map((c) => c.category).join('、')),
          if (diag.topColors.isNotEmpty)
            _row('よく使う色',
                diag.topColors.take(3).map((c) => c.color).join('、')),
          const Divider(height: 24),
          Text(comment, style: const TextStyle(height: 1.6)),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
                width: 110,
                child: Text(label,
                    style: const TextStyle(color: AppColors.textSub))),
            Expanded(
                child: Text(value,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
      );
}
