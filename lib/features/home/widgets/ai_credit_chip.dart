import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/color_tokens.dart';

/// Home ヘッダー右上の小さな AIクレジット残数チップ（Phase 5.18.1）。
/// AIコーデCTAや誘導カードは表示せず、残数の表示のみ。
/// 将来の AIコーデ機能・課金導線に備えて Widget 分離。
class AiCreditChip extends ConsumerWidget {
  const AiCreditChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creditAsync = ref.watch(creditBalanceProvider);
    // 配色は固定（実行時のテーマ分岐なし・UI-9 §17）。
    const colors = ColorTokens.brand;
    // loading/error でも非表示にしない。残数不明は「--」で安定表示。
    // （error時に 0回 と出すと「本当に0」か「通信失敗」か区別できないため --）
    final label = creditAsync.maybeWhen(
      data: (c) => 'AI ${c.total}回',
      orElse: () => 'AI --回',
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.selectedBackground,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.auto_awesome, size: 14, color: colors.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
