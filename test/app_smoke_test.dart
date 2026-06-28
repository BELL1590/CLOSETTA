import 'package:closetta/app.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 起動スモークテスト（mockログイン済み → Home）
///
/// .env を読み込まず SUPABASE_URL 空 → Env.useMock=true。
/// MockData のデモユーザー（onboarding_completed=true）で Home まで遷移する。
/// Supabase / ネットワークには一切アクセスしない。
void main() {
  setUp(() {
    // 念のため空の .env を読み込み済み状態にして useMock=true を確定させる
    dotenv.testLoad(fileInput: '');
  });

  testWidgets('ClosettaApp が起動し Home まで表示できる（例外なし）', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ClosettaApp()));

    // Splash 表示（ProviderScope/Theme/ルーティング初期化で落ちない）
    expect(find.text('CLOSETTA'), findsWidgets);

    // Splash の遷移タイマー（400ms）＋プロバイダ解決を進める
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    // Home が表示される
    expect(find.byType(HomeScreen), findsOneWidget);
    // ボトムナビ5タブ
    expect(find.text('クローゼット'), findsOneWidget);
    expect(find.text('診断'), findsOneWidget);

    // 起動から描画まで例外が発生していない
    expect(tester.takeException(), isNull);
  });
}
