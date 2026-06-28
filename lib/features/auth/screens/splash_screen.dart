import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';

/// SplashScreen：認証状態の判定中に表示するローディング画面。
///
/// 遷移は Router の redirect（authControllerProvider）が担うため、
/// この画面自体は判定を待つだけ（Home を一瞬も表示しない）。
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(AppConstants.appName, style: AppTextStyles.logo),
            SizedBox(height: 8),
            Text(AppConstants.appNameJa, style: AppTextStyles.sub),
            SizedBox(height: 32),
            CircularProgressIndicator(color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}
