import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';

/// Home ヘッダー右上の小さな AIクレジット残数チップ（Phase 5.18.1）。
/// AIコーデCTAや誘導カードは表示せず、残数の表示のみ。
/// 将来の AIコーデ機能・課金導線に備えて Widget 分離。
class AiCreditChip extends ConsumerWidget {
  const AiCreditChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creditAsync = ref.watch(creditBalanceProvider);
    return creditAsync.maybeWhen(
      data: (c) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.auto_awesome,
                    size: 14, color: AppColors.primaryDark),
                const SizedBox(width: 4),
                Text(
                  'AI ${c.total}回',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: AppColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      orElse: () => const SizedBox.shrink(),
    );
  }
}
