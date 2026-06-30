import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../closet_filter_logic.dart';

/// 並び替えボタン（Phase 5.19）。新しい順 / 古い順 / 名前順 / 未着用優先。
class ClosetSortButton extends StatelessWidget {
  final ClosetSort value;
  final ValueChanged<ClosetSort> onChanged;

  const ClosetSortButton({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ClosetSort>(
      initialValue: value,
      tooltip: '並び替え',
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final s in ClosetSort.values)
          PopupMenuItem<ClosetSort>(value: s, child: Text(s.label)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_vert, size: 18, color: AppColors.primaryDark),
            const SizedBox(width: 4),
            Text(
              value.label,
              style: const TextStyle(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
