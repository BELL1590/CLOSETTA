import 'package:flutter/material.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/theme/app_colors.dart';

/// ステータスの1行固定セグメント（Phase 5.21）。
/// 横スクロール・2段折り返しをせず、Row + Expanded で必ず1行に収める。
/// 表示は短縮ラベル（検討/保留/買う/済/見送り）、内部値は既存のまま。
class PurchaseMemoStatusSelector extends StatelessWidget {
  final String selected; // 内部値（considering 等）
  final ValueChanged<String> onChanged;

  const PurchaseMemoStatusSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final entries = PurchaseMemoStatus.shortLabels.entries.toList();
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (final e in entries)
            Expanded(
              child: _segment(
                label: e.value,
                isSelected: selected == e.key,
                onTap: () => onChanged(e.key),
              ),
            ),
        ],
      ),
    );
  }

  Widget _segment({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSub,
          ),
        ),
      ),
    );
  }
}
