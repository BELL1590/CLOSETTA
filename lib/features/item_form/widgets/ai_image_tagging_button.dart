import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';

/// 「AIで情報を入力」ボタン（Phase UI-3 §6.1・登録補助AI）。
/// - 画像未選択時は disabled ＋ 案内文
/// - 解析中はボタン内ローディング（連打防止）
/// - AIクレジットは消費しない（既存仕様）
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
        Semantics(
          button: true,
          label: 'AIでアイテム情報を提案',
          child: OutlinedButton(
            onPressed: (hasImage && !loading) ? onPressed : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: ClosettaBrand.primary,
              side: const BorderSide(color: ClosettaBrand.primary),
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.auto_awesome, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    loading ? '画像から候補を作成しています...' : 'AIで情報を入力',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          hasImage ? '写真からカテゴリ・色・季節などを提案します（確認してから反映できます）' : '画像を選ぶと候補入力を使えます',
          style: const TextStyle(
              fontSize: 11, height: 1.4, color: ClosettaBrand.textSecondary),
        ),
      ],
    );
  }
}
