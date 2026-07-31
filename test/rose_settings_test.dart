import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/design_theme_cache.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/admin/providers/admin_providers.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-7B：CLOSETTA Rose 専用設定画面。
/// 保存処理・Premium/管理者判定・ログアウト・削除は既存ロジックを共有する。
void main() {
  late UserProfile original;

  setUp(() {
    original = MockData.instance.user;
  });
  tearDown(() {
    MockData.instance.user = original;
  });

  void useRose({String plan = 'free'}) {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'closettaRose', plan: plan);
  }

  Future<void> pump(WidgetTester tester,
      {List<Override> overrides = const [],
      Size size = const Size(390, 2400),
      double textScale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const SettingsScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose 設定画面', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('CLOSETTA Premium'), findsOneWidget);
      expect(find.text('デザインスキン'), findsOneWidget);
      expect(find.text('アプリ設定'), findsOneWidget);
      // 既存 standard の項目名は出ない
      expect(find.text('Premiumにアップグレード'), findsNothing);
    });

    testWidgets('standard では既存設定画面のまま', (tester) async {
      await pump(tester);
      expect(find.text('Premiumにアップグレード'), findsOneWidget);
      expect(find.text('デザインスキン'), findsNothing);
      expect(find.text('CLOSETTA Premium'), findsNothing);
    });
  });

  group('プロフィールサマリー', () {
    testWidgets('表示名・メール・Free を表示（頭文字アバター）', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('ゲスト'), findsOneWidget);
      expect(find.text('demo@closetta.app'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('ゲ'), findsOneWidget); // 頭文字
    });

    testWidgets('Premium プランは Premium チップと利用中カード', (tester) async {
      useRose(plan: 'premium');
      await pump(tester);
      expect(find.text('Premium'), findsOneWidget);
      expect(find.text('Premium利用中'), findsOneWidget);
      expect(find.text('詳しく見る'), findsNothing);
      // 復元は Premium でも利用可能
      expect(find.text('購入を復元'), findsOneWidget);
    });
  });

  group('Premiumカード', () {
    testWidgets('Free は確定文言のみで固定価格・無制限を出さない', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('広告なし・登録枠拡張・AI利用枠アップ'), findsOneWidget);
      expect(find.text('詳しく見る'), findsOneWidget);
      expect(find.text('¥480'), findsNothing);
      expect(find.text('¥3,800'), findsNothing);
      expect(find.textContaining('無制限'), findsNothing);
    });

    testWidgets('詳しく見る で既存 Paywall ルートへ遷移', (tester) async {
      useRose();
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => const SettingsScreen()),
        GoRoute(
            path: RouteNames.paywall,
            builder: (_, __) =>
                const Scaffold(body: Text('PAYWALL_DEST'))),
      ]);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('詳しく見る'));
      await tester.pumpAndSettle();
      expect(find.text('PAYWALL_DEST'), findsOneWidget);
    });

    testWidgets('購入を復元：課金未接続（Noop）では安全な案内（成功を偽装しない）',
        (tester) async {
      useRose();
      await pump(tester);
      await tester.tap(find.text('購入を復元'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // mock/未接続では実復元せず、開始不可の安全な案内（Premium 化しない）
      expect(find.text('現在、購入手続きを開始できません'), findsOneWidget);
    });
  });

  group('アプリ設定・地域', () {
    testWidgets('現在地域を表示し、タップで既存の地域変更シートを開く',
        (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('地域'), findsOneWidget);

      await tester.tap(find.text('地域'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('prefecture_field')), findsOneWidget);
    });

    testWidgets('地域未設定でもクラッシュしない（未設定表示）', (tester) async {
      MockData.instance.user = MockData.instance.user.copyWith(
          designTheme: 'closettaRose', prefecture: '', city: '');
      await pump(tester);
      expect(find.text('未設定'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('デザイン', () {
    testWidgets('Rose ではテーマカラー行を出さない（アクセントは固定・UI-4補正）',
        (tester) async {
      useRose();
      await pump(tester);
      // Rose はローズ固定のためテーマカラー変更を出さない
      expect(find.text('テーマカラー'), findsNothing);
      // デザインスキンは表示する
      expect(find.text('デザインスキン'), findsOneWidget);
    });

    testWidgets('デザインスキン変更：4種シート→standardへ変更＋キャッシュ更新',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      useRose();
      await pump(tester);

      await tester.tap(find.text('デザインスキン'));
      await tester.pumpAndSettle();
      expect(find.text('デザインを選択'), findsOneWidget);
      expect(find.text('スタンダード'), findsOneWidget);
      expect(find.text('洋裁室'), findsOneWidget);
      expect(find.text('クローゼット手帳'), findsOneWidget);
      expect(find.text('CLOSETTA Rose'), findsWidgets);

      await tester.tap(find.text('スタンダード'));
      await tester.pumpAndSettle();

      // users.design_theme 更新（mock）＋前回スキンキャッシュ更新＋即時反映
      expect(MockData.instance.user.designTheme, 'standard');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(DesignThemeCache.key), 'standard');
      expect(find.text('Premiumにアップグレード'), findsOneWidget); // standard UI へ
    });
  });

  group('サポート・法務', () {
    testWidgets('利用規約・プライバシー・特商法・問い合わせの導線がある（PROD-5）',
        (tester) async {
      useRose();
      await pump(tester);
      await tester.scrollUntilVisible(
        find.text('特定商取引法に基づく表記'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsOneWidget);
      expect(find.text('お問い合わせ'), findsOneWidget);
      // 準備中案内は廃止（本番の法務ページへ遷移する導線に置換）
      expect(find.text('利用規約 は準備中です'), findsNothing);
    });
  });

  group('管理者メニュー', () {
    testWidgets('管理者のみ表示', (tester) async {
      useRose();
      await pump(tester, overrides: [
        adminStatusProvider.overrideWith((ref) async => true),
      ]);
      expect(find.text('管理者メニュー'), findsOneWidget);
      expect(find.text('管理ダッシュボード'), findsOneWidget);
      expect(find.text('AIプロバイダー状態'), findsOneWidget);
    });

    testWidgets('一般ユーザーには表示しない', (tester) async {
      useRose();
      await pump(tester, overrides: [
        adminStatusProvider.overrideWith((ref) async => false),
      ]);
      expect(find.text('管理者メニュー'), findsNothing);
      expect(find.text('管理ダッシュボード'), findsNothing);
    });
  });

  group('ログアウト・アカウント削除', () {
    testWidgets('ログアウトは確認ダイアログ→キャンセルで維持・実行で signOut',
        (tester) async {
      useRose();
      final fake = FakeAuthRepository(loggedIn: true);
      await pump(tester, overrides: [
        authRepositoryProvider.overrideWithValue(fake),
      ]);

      await tester.scrollUntilVisible(
        find.text('ログアウト'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('ログアウト'));
      await tester.pumpAndSettle();
      expect(find.text('ログアウトしますか？'), findsOneWidget);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(fake.loggedIn, isTrue);

      await tester.tap(find.text('ログアウト'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ログアウトする'));
      await tester.pumpAndSettle();
      expect(fake.loggedIn, isFalse);
    });

    testWidgets('アカウント削除は既存の2段階確認ダイアログ（偽装なし）',
        (tester) async {
      useRose();
      await pump(tester);
      await tester.scrollUntilVisible(
        find.text('アカウントを削除'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('アカウントを削除'));
      await tester.pumpAndSettle();
      expect(find.text('アカウントを削除しますか？'), findsOneWidget);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(find.text('アカウントを削除しますか？'), findsNothing);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3・長いメールでも overflow しない',
        (tester) async {
      // copyWith は email 非対応のため、長いメールのプロフィールを直接構築する
      MockData.instance.user = const UserProfile(
        id: 'mock-user',
        email:
            'very.long.email.address.for.overflow.check@example-domain.com',
        displayName: 'とても長い表示名のユーザーさんです',
        designTheme: 'closettaRose',
        plan: 'free',
        onboardingCompleted: true,
      );
      await pump(tester,
          size: const Size(320, 2600), textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });
}
