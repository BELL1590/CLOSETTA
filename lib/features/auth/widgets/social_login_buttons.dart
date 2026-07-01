import 'package:flutter/material.dart';

import 'apple_sign_in_button.dart';
import 'google_sign_in_button.dart';

/// Platform 別の SNS ログインボタン群（Phase 5.26）。
/// Android：Google のみ。iOS：Apple（上）＋ Google。
class SocialLoginButtons extends StatelessWidget {
  final bool loading;
  final VoidCallback onGoogle;
  final VoidCallback onApple;
  const SocialLoginButtons({
    super.key,
    required this.loading,
    required this.onGoogle,
    required this.onApple,
  });

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    // iOS で第三者ログインを提供する場合は Apple を同等以上に提供する。
    final showApple =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showApple) ...[
          AppleSignInButton(loading: loading, onPressed: onApple),
          const SizedBox(height: 12),
        ],
        GoogleSignInButton(loading: loading, onPressed: onGoogle),
      ],
    );
  }
}
