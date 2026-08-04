import 'dart:io';

import 'package:closetta/app.dart';
import 'package:closetta/core/constants/app_constants.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/domain/services/push/push_route_validator.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/legal/screens/ai_data_usage_screen.dart';
import 'package:closetta/features/settings/screens/notification_settings_screen.dart';
import 'package:closetta/features/settings/screens/profile_settings_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:closetta/shared/widgets/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-7 §34 / §35 / §42：ルーティングと設定トップ。

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  bool loggedIn = true,
  Size size = const Size(420, 3200),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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

Widget _settings() => const ProviderScope(
      child: MaterialApp(home: SettingsScreen()),
    );

/// 設定トップは縦に長いため、テストでは高い View で一度に描画する。
Future<void> _pumpSettings(WidgetTester tester,
    {Size size = const Size(390, 3600), double textScale = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(_settings());
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'free', weatherEnabled: true);
  });

  group('ルーティング（§34）', () {
    testWidgets('ホーム歯車から設定へ push し、下部ナビが消える', (tester) async {
      await _boot(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AppBottomNavigation), findsOneWidget);

      await tester.tap(find.byTooltip('設定'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.byType(SettingsScreen), findsOneWidget);
      // 設定は ShellRoute の外＝下部ナビを表示しない（§2）
      expect(find.byType(AppBottomNavigation), findsNothing);
    });

    testWidgets('設定から戻るとホームへ戻る', (tester) async {
      await _boot(tester);
      await tester.tap(find.byTooltip('設定'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AppBottomNavigation), findsOneWidget);
    });

    testWidgets('プロフィール / 通知 / AIデータ利用の各子画面へ遷移できる', (tester) async {
      final container = await _boot(tester);
      final router = container.read(routerProvider);

      for (final (route, matcher) in <(String, Type)>[
        (RouteNames.profileSettings, ProfileSettingsScreen),
        (RouteNames.notificationSettings, NotificationSettingsScreen),
        (RouteNames.aiDataUsage, AiDataUsageScreen),
      ]) {
        router.push(route);
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(find.byType(matcher), findsOneWidget, reason: route);
        // 子画面も下部ナビを出さない
        expect(find.byType(AppBottomNavigation), findsNothing, reason: route);
        expect(tester.takeException(), isNull, reason: route);
        router.pop();
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
      }
    });

    testWidgets('旧管理者ルート（/settings/admin）は設定へ戻す', (tester) async {
      // Phase OPS-MIGRATE-ADMIN で Flutter 管理画面は撤去した。
      // 旧 state / 旧リンクで開いても管理画面は表示せず、設定へ戻す。
      final container = await _boot(tester);
      final router = container.read(routerProvider);

      for (final legacy in const [
        '/settings/admin',
        '/settings/admin/ai-provider',
        '/settings/admin/test-push',
      ]) {
        router.push(legacy);
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(find.byType(SettingsScreen), findsOneWidget, reason: legacy);
        expect(tester.takeException(), isNull, reason: legacy);
      }
    });

    testWidgets('未認証では保護設定画面へ入れない', (tester) async {
      final container = await _boot(tester, loggedIn: false);
      final router = container.read(routerProvider);

      for (final route in [
        RouteNames.settings,
        RouteNames.profileSettings,
        RouteNames.notificationSettings,
      ]) {
        router.go(route);
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        expect(find.byType(AuthScreen), findsOneWidget, reason: route);
        expect(find.byType(SettingsScreen), findsNothing, reason: route);
      }
    });

    test('Push Deep Link の allowlist に設定の子画面を追加していない', () {
      expect(kPushRouteAllowlist.contains(RouteNames.profileSettings), isFalse);
      expect(kPushRouteAllowlist.contains(RouteNames.notificationSettings),
          isFalse);
      expect(kPushRouteAllowlist.contains(RouteNames.aiDataUsage), isFalse);
      expect(validatePushRoute(RouteNames.settings), RouteNames.settings);
    });

    test('下部ナビは4項目のまま（設定タブを持たない）', () {
      expect(AppBottomNavigation.tabs.length, 4);
      expect(AppBottomNavigation.tabs.map((t) => t.label).toList(),
          ['ホーム', 'クローゼット', '提案', '記録']);
      expect(
        AppBottomNavigation.tabs.any((t) => t.path == RouteNames.settings),
        isFalse,
      );
    });
  });

  group('設定トップ（§35）', () {
    testWidgets('固定ブランドヘッダーと主要セクションが並ぶ', (tester) async {
      await _pumpSettings(tester);

      expect(find.text('設定'), findsOneWidget);
      // 旧 AppBar は使わない（背景と地続きの共通ヘッダー）
      expect(find.byType(AppBar), findsNothing);

      expect(find.text('プラン・利用状況'), findsOneWidget);
      expect(find.text('アプリ設定'), findsOneWidget);
      expect(find.text('通知'), findsOneWidget);
      expect(find.text('プライバシー・法務'), findsOneWidget);
      await _scrollTo(tester, find.text('サポート・アプリ情報'));
      expect(find.text('サポート・アプリ情報'), findsOneWidget);
      await _scrollTo(tester, find.text('アカウント'));
      expect(find.text('アカウント'), findsOneWidget);
    });

    testWidgets('プロフィールカードに表示名・メール・プランが出る', (tester) async {
      await _pumpSettings(tester);

      expect(find.byKey(SettingsScreenKeys.profileCard), findsOneWidget);
      expect(find.text('ゲスト'), findsOneWidget);
      expect(find.text('demo@closetta.app'), findsOneWidget);
      expect(find.text('無料'), findsOneWidget);
      expect(find.text('プロフィールを編集'), findsOneWidget);
    });

    testWidgets('Free は アップグレード導線あり・管理導線なし', (tester) async {
      await _pumpSettings(tester);

      // プラン行と使用状況カードの両方に出る
      expect(find.text('無料プラン'), findsWidgets);
      expect(find.byKey(SettingsScreenKeys.upgradeEntry), findsOneWidget);
      expect(find.byKey(SettingsScreenKeys.restoreEntry), findsOneWidget);
      expect(
          find.byKey(SettingsScreenKeys.manageSubscriptionEntry), findsNothing);
    });

    testWidgets('Premium はアップグレードCTAを出さず管理導線を出す', (tester) async {
      MockData.instance.user = MockData.instance.user.copyWith(plan: 'premium');
      await _pumpSettings(tester);

      expect(find.text('Premiumプラン'), findsOneWidget);
      expect(find.text('すべてのPremium機能を利用できます'), findsOneWidget);
      expect(find.byKey(SettingsScreenKeys.upgradeEntry), findsNothing);
      expect(find.byKey(SettingsScreenKeys.manageSubscriptionEntry),
          findsOneWidget);
      // 復元は常に確認できる
      expect(find.byKey(SettingsScreenKeys.restoreEntry), findsOneWidget);
    });

    testWidgets('使用状況カードが表示される', (tester) async {
      await _pumpSettings(tester);
      await _scrollTo(tester, find.text('使用状況'));
      expect(find.text('アイテム登録数'), findsOneWidget);
    });

    testWidgets('地域・天気・通知の状態が右側ラベルで分かる', (tester) async {
      MockData.instance.user = MockData.instance.user
          .copyWith(prefecture: '東京都', city: '渋谷区', weatherEnabled: false);
      await _pumpSettings(tester);

      await _scrollTo(tester, find.byKey(SettingsScreenKeys.regionEntry));
      expect(find.text('東京都 渋谷区'), findsOneWidget);
      expect(find.text('オフ'), findsWidgets); // 天気連動 / 通知
      await _scrollTo(tester, find.byKey(SettingsScreenKeys.notificationEntry));
      expect(find.text('通知設定'), findsOneWidget);
      expect(find.text('コーデ・着用記録・お知らせ'), findsOneWidget);
      // 通知の全スイッチは設定トップへ展開しない（§9）
      expect(find.text('朝のコーデ通知'), findsNothing);
      expect(find.text('おやすみ時間'), findsNothing);
    });

    testWidgets('法務・AIデータ利用・お問い合わせ・バージョンが並ぶ', (tester) async {
      await _pumpSettings(tester);

      await _scrollTo(tester, find.byKey(SettingsScreenKeys.aiDataUsageEntry));
      expect(find.text('AI機能とデータ利用について'), findsOneWidget);
      expect(find.text('画像や入力情報の取り扱い'), findsOneWidget);
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsOneWidget);

      await _scrollTo(tester, find.text('お問い合わせ'));
      expect(find.text('お問い合わせ'), findsOneWidget);
      // バージョンは単一ソース（ハードコード v1.0.0 を書かない）
      expect(find.text('v${AppConstants.appVersion}'), findsOneWidget);
    });

    testWidgets('広告プライバシー設定は必要な地域のみ表示する', (tester) async {
      // mock 環境では adPrivacyOptionsRequired = false
      await _pumpSettings(tester);
      expect(find.text('広告プライバシー設定'), findsNothing);
    });

    testWidgets('ログアウトとアカウント削除が分離して置かれる', (tester) async {
      await _pumpSettings(tester);

      await _scrollTo(
          tester, find.byKey(SettingsScreenKeys.deleteAccountEntry));
      expect(find.byKey(SettingsScreenKeys.signOutButton), findsOneWidget);
      expect(find.text('ログアウト'), findsOneWidget);
      expect(find.text('アカウントを削除'), findsOneWidget);
      expect(find.text('登録したアイテム・画像・記録などが削除され、元に戻せません'), findsOneWidget);
    });

    testWidgets('320px・フォント1.5倍でも例外・Overflowが出ない', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(prefecture: '神奈川県', city: '相模原市中央区');
      tester.view.physicalSize = const Size(320, 4200);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pumpSettings(tester);
      await _scrollTo(
          tester, find.byKey(SettingsScreenKeys.deleteAccountEntry));
      expect(tester.takeException(), isNull);
    });
  });

  group('不存在の固定（§42）', () {
    testWidgets('テーマ・色・外観の変更項目がない', (tester) async {
      await _pumpSettings(tester);

      for (final banned in [
        'テーマ',
        'テーマカラー',
        'デザイン',
        '外観',
        'ダークモード',
        '色を変更',
        'アクセントカラー',
      ]) {
        expect(find.textContaining(banned), findsNothing, reason: banned);
      }
    });

    testWidgets('AI学習の同意スイッチ・メール変更・アバターアップロードがない', (tester) async {
      await _pumpSettings(tester);

      expect(find.textContaining('AI学習'), findsNothing);
      expect(find.textContaining('メールアドレスを変更'), findsNothing);
      expect(find.textContaining('画像をアップロード'), findsNothing);
    });

    test('設定関連のソースに WebView・ハードコード版数・AI学習同意がない', () {
      final files = [
        ...Directory('lib/features/settings').listSync(recursive: true),
        ...Directory('lib/features/legal').listSync(recursive: true),
      ].whereType<File>().where((f) => f.path.endsWith('.dart'));

      for (final f in files) {
        final src = f.readAsStringSync();
        // コメント（「WebView は使わず…」）は許容し、実装の使用のみ禁止する。
        expect(src.contains('webview_flutter'), isFalse, reason: f.path);
        expect(src.contains('InAppWebView'), isFalse, reason: f.path);
        expect(src.contains('WebViewWidget'), isFalse, reason: f.path);
        expect(src.contains('WebViewController'), isFalse, reason: f.path);
        expect(src.contains("'v1.0.0'"), isFalse, reason: f.path);
        // 同意レコードの追加禁止（コメントでの言及は許容し、文字列リテラルを禁止）
        expect(src.contains("'ai_training'"), isFalse, reason: f.path);
        expect(src.contains("'AI学習同意'"), isFalse, reason: f.path);
        // GPS / 位置情報取得は追加しない
        expect(src.contains('Geolocator'), isFalse, reason: f.path);
      }
    });

    test('ログアウトの処理順序（Push解除→広告破棄→RevenueCat→signOut→refresh）を維持する', () {
      final src = File('lib/features/settings/screens/settings_screen.dart')
          .readAsStringSync();
      final body =
          src.split('Future<void> _signOut()')[1].split('Future<void>')[0];
      final order = [
        'push.onLogout()',
        'ads.disposeAllAds()',
        'rc.logOut()',
        'auth.signOut()',
        'authController.refresh()',
      ];
      var cursor = -1;
      for (final step in order) {
        final at = body.indexOf(step);
        expect(at, greaterThan(cursor), reason: step);
        cursor = at;
      }
      // 二重実行防止のガードがある
      expect(body.contains('if (_signingOut) return;'), isTrue);
    });

    test('アカウント削除は Edge Function へ user ID を渡さない', () {
      final src =
          File('lib/data/repositories/user_repository.dart').readAsStringSync();
      final body = src.split('requestAccountDeletion()')[1];
      expect(body.contains("invoke('delete-account', body: const {})"), isTrue);
      expect(body.split('}').first.contains('_uid'), isFalse);
    });

    test('AIデータ利用ページから同意レコードを保存していない', () {
      final src = File('lib/features/legal/screens/ai_data_usage_screen.dart')
          .readAsStringSync();
      expect(src.contains('recordCurrentConsent'), isFalse);
      expect(src.contains('consentRepository'), isFalse);
      expect(src.contains('Switch('), isFalse);
      expect(src.contains('Checkbox'), isFalse);
    });
  });
}
