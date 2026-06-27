import 'package:flutter/material.dart';
import '../../../core/constants/category_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';

/// 登録アイテム数・小物数・未着用数のサマリ
class ClosetSummaryCard extends StatelessWidget {
  final List<WardrobeItem> items;
  const ClosetSummaryCard({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final total = items.length;
    final accessories = items
        .where((i) => CategoryConstants.accessoryCategories.contains(i.mainCategory))
        .length;
    final unworn = items.where((i) => i.wearCount == 0).length;

    return Row(
      children: [
        _stat('登録アイテム', '$total', Icons.checkroom),
        const SizedBox(width: 12),
        _stat('小物', '$accessories', Icons.diamond_outlined),
        const SizedBox(width: 12),
        _stat('未着用', '$unworn', Icons.bedtime_outlined),
      ],
    );
  }

  Widget _stat(String label, String value, IconData icon) {
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: AppColors.primaryDark, size: 22),
            const SizedBox(height: 6),
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
          ],
        ),
      ),
    );
  }
}
