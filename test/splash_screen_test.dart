import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/features/auth/screens/splash_screen.dart';
import 'package:closetta/shared/widgets/closetta_loading_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 起動/読み込み画面（UI-1：固定ブランドカラー）。
void main() {
  testWidgets('ローディング画面：ロゴ・文言・インジケータが表示される', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ClosettaLoadingScreen()),
    ));
    await tester.pump();

    expect(find.text('CLOSETTA'), findsOneWidget);
    expect(find.text('クローゼットを読み込み中...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('背景は常に固定ブランドカラーになる', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: ClosettaLoadingScreen()),
    ));
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, ColorTokens.brand.background);
  });

  testWidgets('SplashScreen はローディング画面を表示する', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: SplashScreen()),
    ));
    await tester.pump();

    expect(find.byType(ClosettaLoadingScreen), findsOneWidget);
    expect(find.text('CLOSETTA'), findsOneWidget);
  });

  testWidgets('エラー画面：再読み込みボタンが表示される', (tester) async {
    var retried = false;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: ClosettaErrorScreen(onRetry: () => retried = true),
      ),
    ));
    await tester.pump();

    expect(find.text('読み込みに失敗しました'), findsOneWidget);
    await tester.tap(find.text('再読み込み'));
    expect(retried, isTrue);
  });
}
