import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// 「画像から候補を入力」ボタン（Phase 5.32・登録補助AI）。
/// - 画像未選択時は disabled ＋ 案内文
/// - 解析中は loading（連打防止）
class AiImageTaggingButton extends StatelessWidget {
  final bool hasImage;
  final bool loading;
  final VoidCallback? onPressed;

  const AiImageTaggingButton({
    super.key,
    required this.hasImage,
    required this.loading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: (hasImage && !loading) ? onPressed : null,
          icon: loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_awesome, size: 18),
          label: Text(loading ? '画像から候補を作成しています...' : '画像から候補を入力'),
        ),
        const SizedBox(height: 4),
        Text(
          hasImage
              ? 'カテゴリや色などを自動で入力します（確認してから保存できます）'
              : '画像を選ぶと候補入力を使えます',
          style: const TextStyle(fontSize: 11, color: AppColors.textSub),
        ),
      ],
    );
  }
}
