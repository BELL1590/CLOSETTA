import 'package:flutter/material.dart';
import '../../../core/constants/category_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/app_card.dart';

/// 次にやるべき行動カード（§6.2）。
/// 登録状況に応じて「服を登録」「小物を登録」「AIコーデを作る」を出し分ける。
class OnboardingProgressCard extends StatelessWidget {
  final List<WardrobeItem> items;
  final VoidCallback onAddItem;
  final VoidCallback onCreateOutfit;

  const OnboardingProgressCard({
    super.key,
    required this.items,
    required this.onAddItem,
    required this.onCreateOutfit,
  });

  @override
  Widget build(BuildContext context) {
    final total = items.length;
    final accessories = items
        .where((i) => CategoryConstants.accessoryCategories.contains(i.mainCategory))
        .length;

    final (String message, String cta, VoidCallback onTap, IconData icon) =
        switch ((total, accessories)) {
      (0, _) => (
          'まずはよく着る服を3点登録しましょう',
          '服を登録する',
          onAddItem,
          Icons.add_a_photo_outlined,
        ),
      _ when accessories == 0 => (
          '靴やバッグを登録すると、天気に合う提案がしやすくなります',
          '小物を登録する',
          onAddItem,
          Icons.diamond_outlined,
        ),
      _ when total >= 3 => (
          '今日の天気に合わせてコーデを作れます',
          'AIコーデを作る',
          onCreateOutfit,
          Icons.auto_awesome,
        ),
      _ => (
          'あと少し登録すると、AIコーデの精度が上がります',
          '服を登録する',
          onAddItem,
          Icons.add_a_photo_outlined,
        ),
    };

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: AppColors.background,
            child: Icon(icon, color: AppColors.primaryDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, height: 1.4)),
                const SizedBox(height: 4),
                Text(cta,
                    style: const TextStyle(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w700,
                        fontSize: 13)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSub),
        ],
      ),
    );
  }
}
