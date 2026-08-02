import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/color_tokens.dart';

/// システムタブの状態表示チップ（Phase 5.29）。「使用中」「未実装」など。
class AdminStatusChip extends ConsumerWidget {
  final String label;
  final bool active;

  const AdminStatusChip({
    super.key,
    required this.label,
    this.active = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 配色は固定（実行時のテーマ分岐なし・UI-9 §17）。
    const colors = ColorTokens.brand;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: active ? colors.selectedBackground : colors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: active ? colors.selectedBorder : colors.border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: colors.textMain,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
