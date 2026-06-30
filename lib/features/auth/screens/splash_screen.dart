import 'package:flutter/material.dart';

import '../../../shared/widgets/closetta_loading_screen.dart';

/// SplashScreen：認証状態の判定中に表示するローディング画面。
///
/// 遷移は Router の redirect（authControllerProvider）が担うため、
/// この画面自体は判定を待つだけ（Home を一瞬も表示しない）。
/// 見た目はテーマカラー連動（Phase 5.25.1）。
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ClosettaLoadingScreen(message: 'クローゼットを読み込み中...');
  }
}
