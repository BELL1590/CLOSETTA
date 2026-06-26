import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// AI生成中のローディングカード（仕様書 4.3）
class LoadingCard extends StatelessWidget {
  final String message;
  const LoadingCard({super.key, this.message = '生成中です...'});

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

/// 汎用スケルトンブロック
class SkeletonBox extends StatelessWidget {
  final double height;
  final double? width;
  const SkeletonBox({super.key, this.height = 16, this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: AppColors.border.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
