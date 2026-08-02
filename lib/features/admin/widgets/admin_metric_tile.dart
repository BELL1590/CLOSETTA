import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/color_tokens.dart';

/// 管理ダッシュボードの数値タイル（Phase 5.29）。ラベル＋大きめの数字。
class AdminMetricTile extends ConsumerWidget {
  final String label;
  final String value;
  final IconData? icon;

  const AdminMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 配色は固定（実行時のテーマ分岐なし・UI-9 §17）。
    const colors = ColorTokens.brand;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: colors.primaryDark),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(label,
                style: TextStyle(fontSize: 13, color: colors.textSubtle)),
          ),
          Text(value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: colors.textMain,
              )),
        ],
      ),
    );
  }
}
