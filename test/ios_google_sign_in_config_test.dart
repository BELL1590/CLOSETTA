import 'dart:io';

import 'package:closetta/config/env.dart';
import 'package:closetta/data/repositories/social_sign_in_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hotfix: iOS Google ログインクラッシュ対策の設定 guardrail。
/// - Codemagic が GIDClientID / GIDServerClientID / URL scheme を確実に注入する
/// - closetta ディープリンクを壊さない
/// - Dart 側は PlatformException をクラッシュではなく UI エラーへ変換する
/// - Secret 実値・トークン全文をログ/リポジトリに出さない
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final cm = File('codemagic.yaml').readAsStringSync();
  final svc = File('lib/data/repositories/social_sign_in_service.dart')
      .readAsStringSync();
  final screen =
      File('lib/features/auth/screens/auth_screen.dart').readAsStringSync();
  final pbxproj =
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

  group('Info.plist（リポジトリ側）', () {
    test('closetta ディープリンクの URLType がある', () {
      expect(plist.contains('<string>closetta</string>'), true);
      expect(plist.contains('CFBundleURLTypes'), true);
    });

    test('Client ID の実値を直書きしていない（CI注入方式）', () {
      expect(plist.contains('.apps.googleusercontent.com'), false);
      expect(plist.contains('com.googleusercontent.apps.'), false);
    });

    test('Bundle ID は jp.closetta.app（Debug/Release/Profile 一致）', () {
      final matches = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = jp\.closetta\.app;')
          .allMatches(pbxproj);
      expect(matches.length, 3); // Debug / Release / Profile
      expect(pbxproj.contains('PRODUCT_BUNDLE_IDENTIFIER = jp.closetta.app;'),
          true);
    });
  });

  group('codemagic.yaml（iOS 注入・検証）', () {
    test('3変数の存在チェックがあり fail-fast する', () {
      for (final v in [
        'IOS_GOOGLE_CLIENT_ID',
        'IOS_GOOGLE_REVERSED_CLIENT_ID',
        'GOOGLE_SERVER_CLIENT_ID',
      ]) {
        expect(cm.contains('test -n "\${$v:-}"'), true, reason: v);
      }
      expect(
          cm.contains('Google OAuth environment variables are present'), true);
    });

    test('GIDClientID / GIDServerClientID を PlistBuddy で注入する', () {
      expect(
          cm.contains(
              'set_or_add_string "GIDClientID" "\$IOS_GOOGLE_CLIENT_ID"'),
          true);
      expect(
          cm.contains(
              'set_or_add_string "GIDServerClientID" "\$GOOGLE_SERVER_CLIENT_ID"'),
          true);
    });

    test('Reversed Client ID は index 1 の専用 URLType へ（closetta を壊さない）', () {
      expect(cm.contains('CFBundleURLTypes:1:CFBundleURLSchemes:0'), true);
      // 旧実装（index 0 への || true 注入）が残っていない
      expect(
          cm.contains(
              'Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string \$IOS_GOOGLE_REVERSED_CLIENT_ID'),
          false);
    });

    test('注入結果の形式検証（googleusercontent / 反転scheme / iOS≠Web / deeplink維持）', () {
      expect(cm.contains('*.apps.googleusercontent.com'), true);
      expect(cm.contains('com.googleusercontent.apps.*'), true);
      expect(cm.contains('"\$IOS_ID" != "\$SERVER_ID"'), true);
      expect(cm.contains('"\$DEEPLINK" == "closetta"'), true);
      expect(cm.contains('Google iOS plist configuration validated'), true);
    });

    test('IPA ビルドに iOS/Web 両方の Client ID の dart-define を渡す', () {
      expect(
          cm.contains(
              '--dart-define=IOS_GOOGLE_CLIENT_ID="\${IOS_GOOGLE_CLIENT_ID:-}"'),
          true);
      expect(
          cm.contains(
              '--dart-define=GOOGLE_SERVER_CLIENT_ID="\${GOOGLE_SERVER_CLIENT_ID:-}"'),
          true);
    });

    test('google_oauth グループを使う', () {
      expect(cm.contains('- google_oauth'), true);
    });

    test('Archive 内 Info.plist の検証ステップがある', () {
      expect(cm.contains('Archived Runner.app Info.plist not found'), true);
      expect(cm.contains('Archived GIDClientID mismatch'), true);
      expect(cm.contains('Archived GIDServerClientID mismatch'), true);
      expect(cm.contains('Archived Google URL scheme is missing'), true);
      expect(
          cm.contains('Archived Google Sign-In configuration validated'), true);
    });
  });

  group('iOS Client ID の Dart 配線', () {
    test('Env は IOS_GOOGLE_CLIENT_ID を String.fromEnvironment で読む', () {
      final env = File('lib/config/env.dart').readAsStringSync();
      expect(
          env.contains("String.fromEnvironment('IOS_GOOGLE_CLIENT_ID'"), true);
      // iOS Client ID の既定値（実値）を直書きしていない
      expect(
          env.contains('.apps.googleusercontent.com') &&
              RegExp(r"_iosGoogleClientIdDefault\s*=").hasMatch(env),
          false);
      // テスト環境では未設定
      expect(Env.iosGoogleClientId, '');
    });

    test('GoogleSignIn は iOS で clientId、共通で serverClientId を渡す', () {
      expect(
          svc.contains(
              'clientId: (_isIOS && Env.iosGoogleClientId.isNotEmpty)'),
          true);
      // フォーマッタの改行揺れに影響されないよう空白を畳んで比較する。
      expect(
          svc
              .replaceAll(RegExp(r'\s+'), ' ')
              .contains('serverClientId: Env.googleServerClientId.isEmpty'),
          true);
    });

    test('ネイティブ SDK 前に設定ガードがある（空なら signIn を呼ばない）', () {
      expect(svc.contains('_validateGoogleConfiguration()'), true);
      expect(svc.contains('Googleログインの設定が不足しています。'), true);
    });

    testWidgets('iOS で iOS Client ID が空なら SDK を呼ばず例外にする', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        // テスト環境は iosGoogleClientId 未設定 → ガードで例外（SDK 未呼び出し）。
        await expectLater(
          const DefaultSocialSignInService().signInWithGoogle(),
          throwsA(isA<SocialSignInException>()),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('Dart 側の防御（social_sign_in_service / auth_screen）', () {
    test('PlatformException を catch して UI エラーへ変換する', () {
      expect(svc.contains('on PlatformException catch'), true);
      expect(svc.contains("e.code == 'sign_in_canceled'"), true);
      expect(svc.contains('Googleログインを開始できませんでした'), true);
    });

    test('ステージログがある（initialize / authenticate / google-token）', () {
      expect(svc.contains('stage=initialize'), true);
      expect(svc.contains('stage=authenticate'), true);
      expect(svc.contains('stage=google-token'), true);
    });

    test('トークン実値をログに出さない（あり/なし表記のみ）', () {
      // debugPrint 行に idToken / accessToken の実値展開が無いこと
      final logLines =
          svc.split('\n').where((l) => l.contains('debugPrint')).join('\n');
      expect(logLines.contains(r'$idToken'), false);
      expect(logLines.contains(r'${idToken}'), false);
      expect(logLines.contains(r'${auth.idToken}'), false);
      expect(logLines.contains(r'${auth.accessToken}'), false);
      expect(svc.contains("idToken=\${idToken != null ? 'あり' : 'なし'}"), true);
    });

    test('多重タップ・同時ログインを禁止している', () {
      expect(screen.contains('if (_busy) return;'), true);
    });

    test('google_sign_in はメジャーアップデートしていない（6.x 維持）', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec.contains('google_sign_in: ^6.'), true);
    });

    test('AppDelegate に手動 URL ハンドラの重複実装が無い', () {
      final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(delegate.contains('GIDSignIn'), false);
      expect(delegate.contains('open url'), false);
    });
  });
}
