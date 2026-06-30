import 'package:flutter/material.dart';

import '../../../core/theme/app_theme_color.dart';
import '../../../core/theme/color_tokens.dart';

/// テーマカラー選択 BottomSheet（Phase 5.24.1）。
/// 選択された AppThemeColor を返す（キャンセル時は null）。
Future<AppThemeColor?> showThemeColorSheet(
  BuildContext context, {
  required AppThemeColor current,
}) {
  return showModalBottomSheet<AppThemeColor>(
    context: context,
    builder: (sheetCtx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('テーマカラーを選択',
                  style:
                      TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ),
          for (final color in AppThemeColor.values)
            ListTile(
              leading: _swatch(ColorTokens.forColor(color).primary,
                  selected: color == current),
              title: Text(color.label),
              subtitle: Text(color.description),
              trailing: color == current
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onTap: () => Navigator.of(sheetCtx).pop(color),
            ),
          const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

Widget _swatch(Color color, {required bool selected}) {
  return Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? Colors.black54 : Colors.white,
        width: 2,
      ),
    ),
  );
}
