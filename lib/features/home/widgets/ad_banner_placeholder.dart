import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// バナー広告枠のプレースホルダ（Phase 5.18）。
/// 将来 AdMob 等のバナーへ差し替えやすいよう Widget として分離する。
/// このフェーズでは広告SDKは載せず、控えめな枠のみ表示する。
class AdBannerPlaceholder extends StatelessWidget {
  final double height;
  const AdBannerPlaceholder({super.key, this.height = 56});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: const Text(
        '広告スペース',
        style: TextStyle(color: AppColors.textSub, fontSize: 12),
      ),
    );
  }
}
