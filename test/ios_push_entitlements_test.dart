import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-4: iOS Push（APNs 経由 FCM）の entitlements・capability 設定 guardrail。
///
/// - aps-environment を構成別に分ける（Debug=development / Release・Profile=production）
/// - Apple Sign In entitlement を壊さない
/// - Push Notifications capability を Xcode project へ反映する
/// - 輸出コンプライアンス（ITSAppUsesNonExemptEncryption=false）
/// - 署名済み IPA の aps-environment を Codemagic で検証（欠落/開発は失敗）
void main() {
  final release = File('ios/Runner/Runner.entitlements').readAsStringSync();
  final debug = File('ios/Runner/RunnerDebug.entitlements').readAsStringSync();
  final pbxproj =
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final cm = File('codemagic.yaml').readAsStringSync();

  group('aps-environment（構成別）', () {
    test('Release/Profile 用 entitlements は production', () {
      expect(
          RegExp(r'<key>aps-environment</key>\s*<string>production</string>')
              .hasMatch(release),
          true);
    });

    test('Debug 用 entitlements は development', () {
      expect(
          RegExp(r'<key>aps-environment</key>\s*<string>development</string>')
              .hasMatch(debug),
          true);
    });

    test('両 entitlements とも Apple Sign In（Default）を保持する', () {
      for (final e in [release, debug]) {
        expect(e.contains('com.apple.developer.applesignin'), true);
        expect(e.contains('<string>Default</string>'), true);
      }
    });
  });

  group('Xcode project（Push capability 反映）', () {
    test('Debug は RunnerDebug.entitlements を使う', () {
      expect(
          pbxproj.contains(
              'CODE_SIGN_ENTITLEMENTS = Runner/RunnerDebug.entitlements;'),
          true);
    });

    test('Release/Profile は Runner.entitlements を使う（2件）', () {
      expect(
          RegExp(r'CODE_SIGN_ENTITLEMENTS = Runner/Runner\.entitlements;')
              .allMatches(pbxproj)
              .length,
          2);
    });

    test('Push Notifications capability が SystemCapabilities に入っている', () {
      expect(pbxproj.contains('com.apple.Push'), true);
    });

    test('両 entitlements ファイルがプロジェクトに登録されている', () {
      expect(pbxproj.contains('RunnerDebug.entitlements'), true);
      expect(pbxproj.contains('/* Runner.entitlements */'), true);
    });
  });

  group('Info.plist', () {
    test('remote-notification background mode がある', () {
      expect(plist.contains('<string>remote-notification</string>'), true);
    });

    test('ITSAppUsesNonExemptEncryption = false', () {
      expect(
          RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>')
              .hasMatch(plist),
          true);
    });
  });

  group('codemagic.yaml（署名済み IPA の entitlements 検証）', () {
    test('署名済み IPA から aps-environment を取り出す', () {
      expect(cm.contains('codesign -d --entitlements :-'), true);
      expect(cm.contains('Print :aps-environment'), true);
    });

    test('aps-environment 欠落でビルド失敗させる', () {
      expect(
          cm.contains('aps-environment entitlement is missing from signed IPA'),
          true);
    });

    test('TestFlight は production を必須にする', () {
      expect(cm.contains('aps-environment must be production for TestFlight'),
          true);
    });

    test('検証成功メッセージがある', () {
      expect(
          cm.contains(
              'Push entitlement (aps-environment=production) validated'),
          true);
    });
  });
}
