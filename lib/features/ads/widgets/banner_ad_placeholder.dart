import 'package:flutter/material.dart';
import '../../../config/feature_flags.dart';
import '../../../core/theme/app_colors.dart';

/// バナー広告のプレースホルダ（AdMob接続前の枠）
class BannerAdPlaceholder extends StatelessWidget {
  const BannerAdPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    if (!FeatureFlags.ads) return const SizedBox.shrink();
    return Container(
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Text('広告枠（AdMob連携予定）',
          style: TextStyle(color: AppColors.textSub, fontSize: 12)),
    );
  }
}
