import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/closetta_brand.dart';

/// 起動・初期読み込み画面（Phase UI-9 §8）。
///
/// 配色は固定ブランド（端末のダークモードでも黒背景にしない）。
/// 偽の進捗率は出さず、状態だけを伝える。
class ClosettaLoadingScreen extends StatelessWidget {
  final String message;
  const ClosettaLoadingScreen({super.key, this.message = '読み込んでいます…'});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: Semantics(
        liveRegion: true,
        label: '$message。しばらくお待ちください',
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                AppConstants.appName,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  color: ClosettaBrand.primary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: const TextStyle(
                    fontSize: 13, color: ClosettaBrand.textSecondary),
              ),
              const SizedBox(height: 28),
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                    strokeWidth: 3, color: ClosettaBrand.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 初期読み込み失敗時の表示（固定ブランド・再読み込みボタン付き）。
class ClosettaErrorScreen extends StatelessWidget {
  final VoidCallback onRetry;
  const ClosettaErrorScreen({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              AppConstants.appName,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: ClosettaBrand.primary,
              ),
            ),
            const SizedBox(height: 8),
            // 例外全文・内部コードは出さない（UI-9 §19）。
            Semantics(
              liveRegion: true,
              child: const Text('読み込みに失敗しました',
                  style: TextStyle(
                      fontSize: 13, color: ClosettaBrand.textSecondary)),
            ),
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
