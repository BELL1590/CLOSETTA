import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/admin/models/admin_dashboard_summary.dart';
import 'package:closetta/features/admin/screens/admin_dashboard_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.29：管理者ユーザー・管理ダッシュボード。
/// - 一般ユーザーには Settings に管理者メニューが出ない
/// - 管理者には出る・ダッシュボード5タブが表示される
/// - 非管理者が直接開いても集計は出ない
void main() {
  tearDown(() {
    MockData.instance.isAdmin = false;
  });

  group('AdminDashboardSummary.fromMap', () {
    test('JSONをパースできる', () {
      final s = AdminDashboardSummary.fromMap({
        'overview': {
          'totalUsers': 123,
          'newUsersToday': 4,
          'newUsers7d': 18,
          'freeUsers': 120,
          'premiumUsers': 3,
        },
        'users': {
          'onboardingCompleted': 100,
          'onboardingNotCompleted': 23,
          'weatherEnabled': 90,
        },
        'usage': {
          'wardrobeItems': 540,
          'purchaseMemos': 88,
          'outfits': 12,
          'wearLogs': 33,
        },
        'credits': {
          'totalRemainingCredits': 430,
          'rewardCreditsGrantedToday': 9,
          'rewardCreditsGranted7d': 32,
          'usersWithCredits': 25,
        },
        'account': {
          'deletedUsers7d': 0,
          'deleteAccountFunctionAvailable': true,
        },
        'system': {
          'generatedAt': '2026-07-03T00:00:00Z',
          'environment': 'supabase',
          'notes': ['a'],
        },
      });
      expect(s.totalUsers, 123);
      expect(s.newUsersToday, 4);
      expect(s.freeUsers, 120);
      expect(s.premiumUsers, 3);
      expect(s.wardrobeItems, 540);
      expect(s.totalRemainingCredits, 430);
      expect(s.deleteAccountFunctionAvailable, true);
      expect(s.environment, 'supabase');
      expect(s.notes, ['a']);
    });

    test('欠損キーは0/空で落ちない', () {
      final s = AdminDashboardSummary.fromMap(const {});
      expect(s.totalUsers, 0);
      expect(s.notes, isEmpty);
      expect(s.deleteAccountFunctionAvailable, false);
      expect(s.avgItemsPerUser, 0);
    });

    test('平均値の計算', () {
      const s = AdminDashboardSummary(totalUsers: 10, wardrobeItems: 25);
      expect(s.avgItemsPerUser, 2.5);
    });
  });

  group('Settings 管理者メニュー', () {
    Widget app() => const ProviderScope(
          child: MaterialApp(home: SettingsScreen()),
        );

    testWidgets('一般ユーザーには管理者メニューが出ない', (tester) async {
      MockData.instance.isAdmin = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      // Phase UI-7 §24：管理者セクション自体を出さない。
      expect(find.byKey(SettingsScreenKeys.adminSection), findsNothing);
      expect(find.text('管理ダッシュボード'), findsNothing);
    });

    testWidgets('管理者には管理者メニューが出る', (tester) async {
      MockData.instance.isAdmin = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(SettingsScreenKeys.adminSection),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // 最下部の「管理者」セクションにまとめる（通常設定へ混ぜない）。
      expect(find.text('管理者'), findsOneWidget);
      expect(find.text('管理ダッシュボード'), findsOneWidget);
      expect(find.text('AIプロバイダー状態'), findsOneWidget);
      expect(find.text('通知配信'), findsOneWidget);
    });
  });

  group('AdminDashboardScreen', () {
    Widget app() => const ProviderScope(
          child: MaterialApp(home: AdminDashboardScreen()),
        );

    testWidgets('非管理者には集計を出さない', (tester) async {
      MockData.instance.isAdmin = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.text('権限がありません'), findsOneWidget);
      expect(find.text('総ユーザー数'), findsNothing);
    });

    testWidgets('管理者には5タブと概要が表示される', (tester) async {
      MockData.instance.isAdmin = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      // 5タブ
      expect(find.text('概要'), findsOneWidget);
      expect(find.text('ユーザー'), findsOneWidget);
      expect(find.text('利用状況'), findsOneWidget);
      expect(find.text('クレジット'), findsOneWidget);
      expect(find.text('システム'), findsOneWidget);

      // 概要タブの内容（mock 集計値）
      expect(find.text('総ユーザー数'), findsOneWidget);
      expect(find.text('128'), findsOneWidget);
      expect(find.text('Premium人数'), findsOneWidget);
    });

    testWidgets('各タブへ切り替えできる', (tester) async {
      MockData.instance.isAdmin = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.tap(find.text('ユーザー'));
      await tester.pumpAndSettle();
      expect(find.text('Onboarding完了'), findsOneWidget);
      expect(find.text('天気設定ON'), findsOneWidget);

      await tester.tap(find.text('利用状況'));
      await tester.pumpAndSettle();
      expect(find.text('登録アイテム総数'), findsOneWidget);
      expect(find.text('1人あたり平均アイテム数'), findsOneWidget);

      await tester.tap(find.text('クレジット'));
      await tester.pumpAndSettle();
      expect(find.text('残クレジット合計'), findsOneWidget);
      expect(find.text('今日のリワード付与'), findsOneWidget);
      // 管理操作は置かない
      expect(find.text('クレジットを付与'), findsNothing);

      await tester.tap(find.text('システム'));
      await tester.pumpAndSettle();
      expect(find.text('現在の環境'), findsOneWidget);
      expect(find.textContaining('30日削除猶予は未実装'), findsWidgets);
      expect(find.text('admin-dashboard-summary 使用中'), findsOneWidget);
    });
  });
}
