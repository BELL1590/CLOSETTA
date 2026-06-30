import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';

/// 今日のAIコーデ提案への導線カード
class TodayOutfitCard extends StatelessWidget {
  final VoidCallback onTap;
  final Color? color;
  const TodayOutfitCard({super.key, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: color ?? AppColors.primary,
      onTap: onTap,
      child: const Row(
        children: [
          Icon(Icons.auto_awesome, color: Colors.white, size: 28),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('今日のコーデを作る',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700)),
                Text('登録した服から、天気に合わせてコーデを考えます',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: Colors.white),
        ],
      ),
    );
  }
}
