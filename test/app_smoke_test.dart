import 'package:closetta/app.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 起動スモークテスト：モックモードでアプリを起動し、
/// Splash → Home まで遷移して主要要素が描画されることを確認する。
/// （.env 未読込・SUPABASE_URL 空 → Env.useMock=true でモックデータ表示）
void main() {
  testWidgets('アプリが起動し Home まで表示できる', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ClosettaApp()));

    // Splash 表示
    expect(find.text('CLOSETTA'), findsWidgets);

    // Splash の遷移タイマー（400ms）＋プロバイダ解決を進める
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    // Home が表示される
    expect(find.byType(HomeScreen), findsOneWidget);
    // ボトムナビ5タブ
    expect(find.text('ホーム'), findsWidgets);
    expect(find.text('クローゼット'), findsOneWidget);
    expect(find.text('診断'), findsOneWidget);
  });
}
