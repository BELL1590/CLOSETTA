import 'package:flutter/material.dart';
import 'app_error_view.dart';

/// 再試行に特化した簡易ビュー（AsyncValue.error 用）
class AppRetryView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const AppRetryView({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return AppErrorView(
      title: '読み込みに失敗しました',
      message: '通信状況を確認して、もう一度お試しください。',
      onRetry: onRetry,
    );
  }
}
