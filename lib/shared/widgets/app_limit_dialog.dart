import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';

/// Free制限到達のモーダル（§18.2）。Paywall遷移 or 閉じる。
Future<void> showAppLimitDialog(
  BuildContext context, {
  String message =
      '無料プランの利用上限に達しました。\n広告を見ると一時的に追加利用できます。\nPremiumなら広告なしで、より多くの機能を使えます。',
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.lock_outline, color: AppColors.warning),
          SizedBox(width: 8),
          Text('利用上限'),
        ],
      ),
      content: Text(message, style: const TextStyle(height: 1.5)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('閉じる'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(ctx);
            context.push(RouteNames.paywall, extra: message);
          },
          child: const Text('Premiumを見る'),
        ),
      ],
    ),
  );
}
