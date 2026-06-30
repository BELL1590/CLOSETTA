import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/constants/app_constants.dart';

/// テーマカラー連動の起動/初期読み込み画面（Phase 5.25.1）。
/// 背景=background、ロゴ=primaryDark、ローディング=primary、補足=textSubtle。
class ClosettaLoadingScreen extends ConsumerWidget {
  final String message;
  const ClosettaLoadingScreen({super.key, this.message = 'クローゼットを読み込み中...'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              AppConstants.appName,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: colors.primaryDark,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(fontSize: 13, color: colors.textSubtle),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                  strokeWidth: 3, color: colors.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// 初期読み込み失敗時の表示（テーマカラー連動・再読み込みボタン付き）。
class ClosettaErrorScreen extends ConsumerWidget {
  final VoidCallback onRetry;
  const ClosettaErrorScreen({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              AppConstants.appName,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: colors.primaryDark,
              ),
            ),
            const SizedBox(height: 8),
            Text('読み込みに失敗しました',
                style: TextStyle(fontSize: 13, color: colors.textSubtle)),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('再読み込み'),
            ),
          ],
        ),
      ),
    );
  }
}
