import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';

/// ホームのクイックアクション（服追加/小物追加/着用記録）。
/// 共有導線はアイテム詳細・コーデ・着用記録から文脈的に開く（Phase 5.36）。
class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = <(IconData, String, String)>[
      (Icons.add_a_photo_outlined, '服を追加', RouteNames.itemForm),
      (Icons.diamond_outlined, '小物を追加', RouteNames.itemForm),
      (Icons.event_available_outlined, '着用記録', RouteNames.wearLog),
    ];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.85,
      children: actions
          .map((a) => AppCard(
                padding: const EdgeInsets.all(8),
                onTap: () => context.push(a.$3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(a.$1, color: AppColors.primaryDark),
                    const SizedBox(height: 6),
                    Text(a.$2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ))
          .toList(),
    );
  }
}
