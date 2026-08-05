import 'dart:io';

import 'package:closetta/app.dart';
import 'package:closetta/core/constants/app_constants.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/app_colors.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/domain/services/push/push_route_validator.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/legal/screens/ai_data_usage_screen.dart';
import 'package:closetta/features/legal/screens/contact_screen.dart';
import 'package:closetta/features/legal/screens/legal_document_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';
import 'support/fake_auth_repository.dart';

/// Phase UI-9 §17 / §19 / §25 / §34：全画面QAのガードレール（ソース検査中心）。
///
/// ソース検査は OS に依存しないよう、改行を LF・パス区切りを `/` に
/// 正規化してから比較する（[dartSources] / [readSourceSync]）。

/// 行コメント（`//` 以降）を落としたコード部分だけを返す。
String _codeOnly(String line) => line.split('//').first;

void main() {
  group('ソース検査のクロスプラットフォーム正規化', () {
    test('改行コードを LF へ正規化する（CRLF / CR でも同じ結果）', () {
      expect(normalizeNewlines('a\r\nb'), 'a\nb');
      expect(normalizeNewlines('a\rb'), 'a\nb');
      expect(normalizeNewlines('a\nb'), 'a\nb');
      // 複数行パターンの照合が OS に依存しない
      const pattern = 'revoke all on function\n  public.foo';
      expect(
          normalizeNewlines('revoke all on function\r\n  public.foo')
              .contains(pattern),
          isTrue);
    });

    test('パス区切りを / へ正規化する（Windows の \\ でも同じ結果）', () {
      expect(posixPath(r'lib\core\constants\app_constants.dart'),
          'lib/core/constants/app_constants.dart');
      expect(posixPath('lib/core/constants/app_constants.dart'),
          'lib/core/constants/app_constants.dart');
      // 除外判定が OS に依存しない
      expect(
        posixPath(r'lib\core\constants\app_constants.dart')
            .endsWith('core/constants/app_constants.dart'),
        isTrue,
      );
    });

    test('dartSources はパスを正規化し .dart のみを返す', () {
      final sources = dartSources('lib').toList();
      expect(sources, isNotEmpty);
      for (final f in sources) {
        expect(f.path.contains(r'\'), isFalse, reason: f.path);
        expect(f.path.endsWith('.dart'), isTrue, reason: f.path);
        expect(f.source.contains('\r'), isFalse, reason: f.path);
      }
      // 単一ソースの定義元を確実に見つけられる
      expect(
        sources
            .any((f) => f.path.endsWith('core/constants/app_constants.dart')),
        isTrue,
      );
    });
  });

  group('旧テーマ・スキン分岐（§17）', () {
    test('実行時のテーマ分岐が0件', () {
      final violations = <String>[];
      for (final f in dartSources('lib')) {
        for (final (i, line) in f.source.split('\n').indexed) {
          final code = _codeOnly(line);
          for (final banned in [
            'isRose',
            'closettaRose',
            'colorTokensProvider',
            'designTokensProvider',
            'ThemeMode.dark',
            'ThemeMode.system',
          ]) {
            if (code.contains(banned)) {
              violations.add('${f.path}:${i + 1}: $banned');
            }
          }
        }
      }
      expect(violations, isEmpty,
          reason: '実行時テーマ分岐が残っています:\n${violations.join('\n')}');
    });

    test('テーマ・色・ダーク切替のUIが存在しない', () {
      final violations = <String>[];
      final banned = RegExp(
          r"'[^'\n]*(テーマカラー|テーマを選|配色を選|色を変更|アクセントカラー|ダークモード|外観設定)[^'\n]*'");
      for (final f in dartSources('lib')) {
        for (final (i, line) in f.source.split('\n').indexed) {
          if (banned.hasMatch(_codeOnly(line))) {
            violations.add('${f.path}:${i + 1}');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('AppColors は固定ブランドから導出される（独自パレットを持たない）', () {
      expect(AppColors.background, ClosettaBrand.background);
      expect(AppColors.surface, ClosettaBrand.surface);
      expect(AppColors.primary, ClosettaBrand.primary);
      expect(AppColors.textMain, ClosettaBrand.textPrimary);
      expect(AppColors.textSub, ClosettaBrand.textSecondary);
      expect(AppColors.border, ClosettaBrand.border);
      expect(AppColors.accent, ClosettaBrand.weatherAccent);
    });
  });

  group('ログ安全化（§25）', () {
    test('例外全文・stack trace・秘密情報をログへ出さない', () {
      final violations = <String>[];
      // 文字列リテラル内で $e / $st をそのまま埋め込んでいないか。
      final rawException = RegExp(r'\$e[^a-zA-Z_{]|\$\{e\}|\$st[^a-zA-Z_]');
      for (final f in dartSources('lib')) {
        for (final (i, line) in f.source.split('\n').indexed) {
          final code = _codeOnly(line);
          if (!code.contains('debugPrint(') &&
              !code.contains('developer.log(')) {
            continue;
          }
          if (rawException.hasMatch(code)) {
            violations.add('${f.path}:${i + 1}: $line');
          }
        }
      }
      expect(violations, isEmpty,
          reason: '例外全文をログへ出しています:\n${violations.join('\n')}');
    });

    test('storage path / token / メールをログへ出さない', () {
      final violations = <String>[];
      for (final f in dartSources('lib')) {
        for (final (i, line) in f.source.split('\n').indexed) {
          final code = _codeOnly(line);
          if (!code.contains('debugPrint(') &&
              !code.contains('developer.log(')) {
            continue;
          }
          for (final banned in [
            r'$storagePath',
            r'$token',
            r'$email',
            r'$sessionId',
            r'$signedUrl',
            r'$userId',
          ]) {
            if (code.contains(banned)) {
              violations.add('${f.path}:${i + 1}: $banned');
            }
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });
  });

  group('画面表示の安全性（§19）', () {
    test('例外型名・内部用語を Text へ直接出していない', () {
      final violations = <String>[];
      final banned = RegExp(
          r"Text\(\s*'[^'\n]*(PostgrestException|FunctionException|SocketException|StackTrace|statusCode)");
      for (final f in dartSources('lib')) {
        if (banned.hasMatch(f.source)) violations.add(f.path);
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });
  });

  group('禁止機能の不存在（§34）', () {
    test('WebView・インタースティシャル広告・GPS取得がない', () {
      for (final f in dartSources('lib')) {
        expect(f.source.contains('webview_flutter'), isFalse, reason: f.path);
        expect(f.source.contains('WebViewWidget'), isFalse, reason: f.path);
        expect(f.source.contains('InAppWebView'), isFalse, reason: f.path);
        expect(f.source.contains('InterstitialAd'), isFalse, reason: f.path);
        expect(f.source.contains('AppOpenAd'), isFalse, reason: f.path);
        expect(f.source.contains('Geolocator'), isFalse, reason: f.path);
      }
    });

    test('依存関係に WebView / 位置情報パッケージがない', () {
      final pubspec = readSourceSync('pubspec.yaml');
      for (final banned in [
        'webview_flutter',
        'flutter_inappwebview',
        'geolocator',
        'location:',
      ]) {
        expect(pubspec.contains(banned), isFalse, reason: banned);
      }
    });

    test('バージョンをハードコードしていない（§26）', () {
      final violations = <String>[];
      for (final f in dartSources('lib')) {
        // 単一ソースの定義元だけを除外する（パスは '/' 区切りに正規化済み）。
        if (f.path.endsWith('core/constants/app_constants.dart')) continue;
        for (final (i, line) in f.source.split('\n').indexed) {
          if (_codeOnly(line).contains("'1.0.0'") ||
              _codeOnly(line).contains("'v1.0.0'")) {
            violations.add('${f.path}:${i + 1}');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
      // pubspec と単一ソースが一致していること。
      final pubspec = readSourceSync('pubspec.yaml');
      final match =
          RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true)
              .firstMatch(pubspec);
      expect(match, isNotNull);
      expect(AppConstants.appVersion, match!.group(1));
    });
  });

  group('初回導線・Deep Link（§15 / §16）', () {
    Future<ProviderContainer> boot(WidgetTester tester,
        {bool loggedIn = true}) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(overrides: [
        authRepositoryProvider
            .overrideWithValue(FakeAuthRepository(loggedIn: loggedIn)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const ClosettaApp()));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      return container;
    }

    testWidgets('未認証は Auth へ。保護ルートへ入れない', (tester) async {
      final container = await boot(tester, loggedIn: false);
      expect(find.byType(AuthScreen), findsOneWidget);
      final router = container.read(routerProvider);
      for (final route in [
        RouteNames.home,
        RouteNames.settings,
        RouteNames.paywall,
        RouteNames.premiumSuccess,
      ]) {
        router.go(route);
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        expect(find.byType(AuthScreen), findsOneWidget, reason: route);
      }
    });

    testWidgets('法務・問い合わせ・AIデータ利用は未認証でも開ける', (tester) async {
      final container = await boot(tester, loggedIn: false);
      final router = container.read(routerProvider);

      router.push(RouteNames.legal);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.byType(LegalDocumentScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      router.push(RouteNames.contact);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.byType(ContactScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      router.push(RouteNames.aiDataUsage);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.byType(AiDataUsageScreen), findsOneWidget);
    });

    testWidgets('既存ユーザーは Home（Auth へ戻らない）', (tester) async {
      await boot(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AuthScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('Push Deep Link の allowlist を広げていない', () {
      expect(kPushRouteAllowlist, {
        RouteNames.home,
        RouteNames.wearLog,
        RouteNames.closet,
        RouteNames.settings,
        // Phase OPS-3.1: 固定の問い合わせ履歴のみ（Ticket ID 付きは不可）。
        RouteNames.supportTickets,
      });
      // 課金完了・設定子画面は外部から開かせない
      expect(validatePushRoute(RouteNames.premiumSuccess), isNull);
      expect(validatePushRoute(RouteNames.profileSettings), isNull);
      expect(validatePushRoute('/settings/admin'), isNull);
      expect(validatePushRoute('https://example.com'), isNull);
      // Ticket ID 付きの Deep Link は追加していない（OPS-3.1）。
      expect(validatePushRoute(RouteNames.supportTicketDetail), isNull);
      expect(validatePushRoute(RouteNames.supportTicketNew), isNull);
      expect(validatePushRoute(null), isNull);
    });

    test('認証 Deep Link スキームを維持している', () {
      final manifest =
          readSourceSync('android/app/src/main/AndroidManifest.xml');
      expect(manifest.contains('android:scheme="closetta"'), isTrue);
      expect(manifest.contains('android:host="auth-callback"'), isTrue);
    });
  });

  group('Android / iOS 設定（§26〜§28）', () {
    test('Android：通知アイコン・ラベル・権限が設定されている', () {
      final manifest =
          readSourceSync('android/app/src/main/AndroidManifest.xml');
      expect(manifest.contains('android:label="CLOSETTA"'), isTrue);
      expect(manifest.contains('POST_NOTIFICATIONS'), isTrue);
      expect(
          manifest.contains(
              'com.google.firebase.messaging.default_notification_icon'),
          isTrue);
      expect(manifest.contains('@drawable/ic_stat_closetta'), isTrue);
      // 通知アイコンの差し替えTODOは解消済み（AdMob App ID の注入メモは別件）
      expect(manifest.contains('通知アイコンへ差し替えること'), isFalse);
      expect(
          File('android/app/src/main/res/drawable/ic_stat_closetta.xml')
              .existsSync(),
          isTrue);
    });

    test('Android：ローカル通知も同じ small icon を使う', () {
      final src =
          readSourceSync('lib/domain/services/push/fcm_push_service.dart');
      expect(src.contains("'ic_stat_closetta'"), isTrue);
      expect(
          src.contains("AndroidInitializationSettings('@mipmap/ic_launcher')"),
          isFalse);
    });

    test('iOS：必要な Info.plist キーがある', () {
      final plist = readSourceSync('ios/Runner/Info.plist');
      for (final key in [
        'CFBundleDisplayName',
        'NSCameraUsageDescription',
        'NSPhotoLibraryUsageDescription',
        'CFBundleURLTypes',
      ]) {
        expect(plist.contains(key), isTrue, reason: key);
      }
    });

    test('iOS：起動画面が固定オフホワイト（白のままにしない）', () {
      final storyboard =
          readSourceSync('ios/Runner/Base.lproj/LaunchScreen.storyboard');
      expect(storyboard.contains('red="1" green="1" blue="1"'), isFalse);
      expect(storyboard.contains('0.98039215686274506'), isTrue);
    });
  });

  group('リリース準備ドキュメント（§31）', () {
    test('RELEASE_READINESS_UI9.md があり、秘密値を含まない', () {
      final f = File('docs/RELEASE_READINESS_UI9.md');
      expect(f.existsSync(), isTrue);
      final src = readSourceSync(f.path);
      for (final section in [
        'コード完了',
        '実機確認済み',
        '未確認',
        '外部コンソール作業',
        '法務確認',
        'ストア素材',
        'リリース阻害',
      ]) {
        expect(src.contains(section), isTrue, reason: section);
      }
      // secret 値を書かない
      for (final banned in [
        'sk_',
        'appl_',
        'goog_',
        'BEGIN PRIVATE KEY',
        'eyJhbGciOi',
      ]) {
        expect(src.contains(banned), isFalse, reason: banned);
      }
    });
  });
}
