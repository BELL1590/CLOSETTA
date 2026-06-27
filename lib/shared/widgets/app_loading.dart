import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// 中央ローディング
class AppLoading extends StatelessWidget {
  const AppLoading({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: AppColors.primary));
}

/// AI生成中のローディングカード
class AppLoadingCard extends StatelessWidget {
  final String message;
  const AppLoadingCard({super.key, this.message = '生成中です...'});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 16),
            Text(message, style: const TextStyle(color: AppColors.textSub)),
          ],
        ),
      ),
    );
  }
}
