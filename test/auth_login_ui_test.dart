import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/auth/widgets/social_login_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.26：Platform 別の SNS ログインボタン表示。
Widget _buttons(TargetPlatform platform) => MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(
        body: SocialLoginButtons(
            loading: false, onGoogle: () {}, onApple: () {}),
      ),
    );

Widget _screen(TargetPlatform platform) => ProviderScope(
      child: MaterialApp(
        theme: ThemeData(platform: platform),
        home: const AuthScreen(),
      ),
    );

void main() {
  testWidgets('Android は Google のみ（Apple 非表示）', (tester) async {
    await tester.pumpWidget(_buttons(TargetPlatform.android));
    await tester.pumpAndSettle();

    expect(find.text('Googleで続ける'), findsOneWidget);
    expect(find.text('Appleで続ける'), findsNothing);
  });

  testWidgets('iOS は Apple + Google', (tester) async {
    await tester.pumpWidget(_buttons(TargetPlatform.iOS));
    await tester.pumpAndSettle();

    expect(find.text('Appleで続ける'), findsOneWidget);
    expect(find.text('Googleで続ける'), findsOneWidget);
  });

  testWidgets('loading 中はボタンが無効化される（二重押し防止）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: Scaffold(
        body: SocialLoginButtons(loading: true, onGoogle: () {}, onApple: () {}),
      ),
    ));
    await tester.pump();

    final apple =
        tester.widget<ElevatedButton>(find.byType(ElevatedButton).first);
    expect(apple.onPressed, isNull);
    final google =
        tester.widget<OutlinedButton>(find.byType(OutlinedButton).first);
    expect(google.onPressed, isNull);
  });

  testWidgets('AuthScreen：SNSボタンと「メールで続ける」が共存する（Android）',
      (tester) async {
    await tester.pumpWidget(_screen(TargetPlatform.android));
    await tester.pumpAndSettle();

    expect(find.text('Googleで続ける'), findsOneWidget);
    expect(find.text('Appleで続ける'), findsNothing);
    // 初期段階はメール入力欄ではなく「メールで続ける」ボタン（OTPフロー）
    expect(find.text('メールで続ける'), findsOneWidget);
    expect(find.text('メールアドレス'), findsNothing);
    expect(find.textContaining('または'), findsOneWidget);
    // パスワード認証の痕跡が無いこと（PROD-5）
    expect(find.text('パスワード（6文字以上）'), findsNothing);
    expect(find.text('新規登録'), findsNothing);
  });

  testWidgets('AuthScreen：iOS では Apple + Google + メールで続ける',
      (tester) async {
    await tester.pumpWidget(_screen(TargetPlatform.iOS));
    await tester.pumpAndSettle();

    expect(find.text('Appleで続ける'), findsOneWidget);
    expect(find.text('Googleで続ける'), findsOneWidget);
    expect(find.text('メールで続ける'), findsOneWidget);
  });

  testWidgets('「メールで続ける」→ メール入力 → 6桁OTP入力へ遷移する',
      (tester) async {
    await tester.pumpWidget(_screen(TargetPlatform.android));
    await tester.pumpAndSettle();

    await tester.tap(find.text('メールで続ける'));
    await tester.pump();
    expect(find.text('メールアドレス'), findsOneWidget);
    expect(find.text('認証コードを送る'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'user@example.com');
    await tester.tap(find.text('認証コードを送る'));
    // 再送カウントダウン（periodic timer）が動くため pumpAndSettle は使わない。
    await tester.pump(); // sendEmailOtp（mock no-op）完了 → setState
    await tester.pump();
    // mock 環境（Supabase 未設定）でも sendEmailOtp は no-op 成功 → OTP 段階へ
    expect(find.text('認証コードを入力'), findsOneWidget);
    expect(find.text('認証する'), findsOneWidget);
    expect(find.textContaining('コードを再送'), findsOneWidget);
  });
}
