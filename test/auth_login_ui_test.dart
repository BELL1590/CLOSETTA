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

  testWidgets('AuthScreen：SNSボタンとメールログインUIが共存する（Android）',
      (tester) async {
    await tester.pumpWidget(_screen(TargetPlatform.android));
    await tester.pumpAndSettle();

    expect(find.text('Googleで続ける'), findsOneWidget);
    expect(find.text('Appleで続ける'), findsNothing);
    expect(find.text('メールアドレス'), findsOneWidget);
    expect(find.textContaining('または'), findsOneWidget);
  });

  testWidgets('AuthScreen：iOS では Apple + Google + メール', (tester) async {
    await tester.pumpWidget(_screen(TargetPlatform.iOS));
    await tester.pumpAndSettle();

    expect(find.text('Appleで続ける'), findsOneWidget);
    expect(find.text('Googleで続ける'), findsOneWidget);
    expect(find.text('メールアドレス'), findsOneWidget);
  });
}
