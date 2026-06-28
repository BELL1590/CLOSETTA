import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// 確認ダイアログ（削除など）。OKなら true を返す。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'OK',
  String cancelLabel = 'キャンセル',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            confirmLabel,
            style: TextStyle(
                color: destructive ? AppColors.warning : AppColors.primaryDark),
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}
