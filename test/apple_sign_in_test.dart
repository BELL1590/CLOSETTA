import 'dart:io';

import 'package:closetta/features/auth/widgets/apple_sign_in_button.dart';
import 'package:closetta/features/auth/widgets/google_sign_in_button.dart';
import 'package:closetta/features/auth/widgets/social_login_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.38: iOS Sign in with Apple の設定・配線 guardrail。
void main() {
  group('iOS 設定（entitlements / Xcode / Codemagic）', () {
    final entitlements =
        File('ios/Runner/Runner.entitlements').readAsStringSync();
    final pbxproj =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final cm = File('codemagic.yaml').readAsStringSync();

    test('Runner.entitlements に Sign in with Apple（Default）がある', () {
      expect(entitlements.contains('com.apple.developer.applesignin'), true);
      expect(entitlements.contains('<string>Default</string>'), true);
    });

    test('RunnerDebug.entitlements にも Sign in with Apple を保持（Debug で壊さない）', () {
      final debug =
          File('ios/Runner/RunnerDebug.entitlements').readAsStringSync();
      expect(debug.contains('com.apple.developer.applesignin'), true);
      expect(debug.contains('<string>Default</string>'), true);
    });

    test('CODE_SIGN_ENTITLEMENTS は構成別（Release/Profile=本番, Debug=開発）', () {
      // aps-environment を構成別に分けるため Debug は専用 entitlements を使う。
      // Release / Profile は Runner.entitlements（production）の2件。
      expect(
          RegExp(r'CODE_SIGN_ENTITLEMENTS = Runner/Runner\.entitlements;')
              .allMatches(pbxproj)
              .length,
          2);
      // Debug は RunnerDebug.entitlements（development）の1件。
      expect(
          RegExp(r'CODE_SIGN_ENTITLEMENTS = Runner/RunnerDebug\.entitlements;')
              .allMatches(pbxproj)
              .length,
          1);
      // Bundle ID は変更しない
      expect(
          RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = jp\.closetta\.app;')
              .allMatches(pbxproj)
              .length,
          3);
    });

    test('Codemagic に entitlement 検証ステップがある', () {
      expect(cm.contains('Runner.entitlements is missing'), true);
      expect(cm.contains('com.apple.developer.applesignin:0'), true);
      expect(cm.contains('Sign in with Apple entitlement validated'), true);
      expect(cm.contains('CODE_SIGN_ENTITLEMENTS is not wired'), true);
    });

    test('.p8 / Client Secret をリポジトリに置いていない', () {
      expect(
          Directory('.')
              .listSync(recursive: true)
              .whereType<File>()
              .any((f) => f.path.endsWith('.p8')),
          false);
    });
  });

  group('Dart 配線（nonce / signInWithIdToken / 氏名保存）', () {
    final svc = File('lib/data/repositories/social_sign_in_service.dart')
        .readAsStringSync();
    final repo =
        File('lib/data/repositories/auth_repository.dart').readAsStringSync();

    test('Apple へ SHA-256 nonce、Supabase へ raw nonce を渡す', () {
      expect(svc.contains('sha256.convert(utf8.encode(rawNonce))'), true);
      expect(svc.contains('nonce: hashedNonce'), true);
      expect(repo.contains('nonce: tokens.rawNonce'), true);
      expect(repo.contains('OAuthProvider.apple'), true);
    });

    test('identityToken null なら Supabase を呼ばず例外にする', () {
      expect(svc.contains("idToken == null || idToken.isEmpty"), true);
      expect(svc.contains('Apple認証情報を取得できませんでした。'), true);
    });

    test('キャンセルは null 返却（UIエラーにしない）・失敗は例外変換', () {
      expect(svc.contains('AuthorizationErrorCode.canceled'), true);
      expect(svc.contains("debugPrint('[auth][apple] canceled')"), true);
      expect(svc.contains('Appleログインに失敗しました。'), true);
      // PlatformException もクラッシュではなく UI エラーへ
      expect(svc.contains('Appleログインを開始できませんでした'), true);
    });

    test('ステージログがあり、nonce/token の実値を出さない', () {
      for (final s in [
        'stage=nonce',
        'stage=authenticate',
        'stage=apple-token',
        'stage=supabase-token',
        'stage=session',
      ]) {
        expect(svc.contains(s) || repo.contains(s), true, reason: s);
      }
      final logLines = [svc, repo]
          .join('\n')
          .split('\n')
          .where((l) => l.contains('debugPrint'))
          .join('\n');
      for (final secret in [
        r'$rawNonce',
        r'${rawNonce}',
        r'$hashedNonce',
        r'$idToken',
        r'${tokens.idToken}',
        r'${tokens.rawNonce}',
      ]) {
        expect(logLines.contains(secret), false, reason: secret);
      }
    });

    test('氏名は初回のみ保存・既存 full_name を上書きしない・失敗しても成功扱い', () {
      expect(repo.contains('_saveAppleNameOnFirstLogin'), true);
      expect(repo.contains("meta['full_name']"), true);
      expect(repo.contains('existing.isNotEmpty) return'), true);
      expect(repo.contains("'given_name'"), true);
      expect(repo.contains("'family_name'"), true);
      // best-effort（catch して login を落とさない）
      expect(repo.contains('name metadata save failed'), true);
    });

    test('Google ログイン実装は変更していない（回帰なし）', () {
      expect(repo.contains('OAuthProvider.google'), true);
      expect(
          File('pubspec.yaml')
              .readAsStringSync()
              .contains('google_sign_in: ^6.'),
          true);
    });
  });

  group('UI（プラットフォーム分岐・busy 共通制御）', () {
    Widget app(TargetPlatform platform) => MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: SocialLoginButtons(
              loading: false,
              onGoogle: () {},
              onApple: () {},
            ),
          ),
        );

    testWidgets('iOS では Apple ボタンを Google の上に表示', (tester) async {
      await tester.pumpWidget(app(TargetPlatform.iOS));
      expect(find.byType(AppleSignInButton), findsOneWidget);
      expect(find.byType(GoogleSignInButton), findsOneWidget);
      final appleY = tester.getTopLeft(find.byType(AppleSignInButton)).dy;
      final googleY = tester.getTopLeft(find.byType(GoogleSignInButton)).dy;
      expect(appleY < googleY, true);
    });

    testWidgets('Android では Apple ボタンを表示しない', (tester) async {
      await tester.pumpWidget(app(TargetPlatform.android));
      expect(find.byType(AppleSignInButton), findsNothing);
      expect(find.byType(GoogleSignInButton), findsOneWidget);
    });

    testWidgets('loading 中は Google / Apple 両方とも無効', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: SocialLoginButtons(
            loading: true,
            onGoogle: () {},
            onApple: () {},
          ),
        ),
      ));
      final buttons = tester
          .widgetList<ButtonStyleButton>(find.bySubtype<ButtonStyleButton>());
      expect(buttons.isNotEmpty, true);
      for (final b in buttons) {
        expect(b.onPressed, isNull);
      }
    });
  });
}
