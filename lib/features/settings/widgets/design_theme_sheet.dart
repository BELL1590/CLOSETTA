import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';

/// デザインテーマ選択 BottomSheet（Phase 5.24）。
/// 選択された AppDesignTheme を返す（キャンセル時は null）。
Future<AppDesignTheme?> showDesignThemeSheet(
  BuildContext context, {
  required AppDesignTheme current,
}) {
  return showModalBottomSheet<AppDesignTheme>(
    context: context,
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('デザインを選択',
                  style:
                      TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ),
          for (final theme in AppDesignTheme.values)
            ListTile(
              leading: Icon(
                theme == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: theme == current
                    ? AppColors.primary
                    : AppColors.textSub,
              ),
              title: Text(theme.label),
              subtitle: Text(theme.description),
              onTap: () => Navigator.of(sheetCtx).pop(theme),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
