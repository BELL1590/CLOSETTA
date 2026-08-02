import 'dart:async';
import 'dart:io';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/subscription_state.dart';
import 'package:closetta/data/models/usage_limits.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:closetta/domain/services/analytics_service.dart';
import 'package:closetta/domain/services/revenuecat/revenuecat_service.dart';
import 'package:closetta/features/billing/paywall_reason.dart';
import 'package:closetta/features/billing/premium_benefits.dart';
import 'package:closetta/features/billing/screens/paywall_screen.dart';
import 'package:closetta/features/billing/screens/premium_success_screen.dart';
import 'package:closetta/features/billing/widgets/paywall_parts.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_revenuecat_service.dart';

/// Phase UI-8 §27〜§29：Paywall・Offering・購入・課金完了。

/// plan を差し替えられる UserRepository（Supabase 反映の確認をテストする）。
class _StubUserRepository extends UserRepository {
  _StubUserRepository({this.plan = 'free'});

  String plan;
  int fetchCalls = 0;

  @override
  Future<UserProfile?> fetchCurrentProfile() async {
    fetchCalls++;
    return MockData.instance.user.copyWith(plan: plan);
  }
}

/// 送信イベントを記録する AnalyticsService。
class _RecordingAnalytics extends AnalyticsService {
  _RecordingAnalytics(super.repo);

  final events = <({String name, Map<String, dynamic> props})>[];

  @override
  void log(String eventName, {Map<String, dynamic> properties = const {}}) {
    events.add((name: eventName, props: properties));
  }

  Iterable<({String name, Map<String, dynamic> props})> named(String n) =>
      events.where((e) => e.name == n);
}

Future<GoRouter> _pumpPaywall(
  WidgetTester tester, {
  List<Override> overrides = const [],
  String? reason,
  Size size = const Size(390, 2400),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final router = GoRouter(
    initialLocation: RouteNames.paywall,
    routes: [
      GoRoute(path: RouteNames.home, builder: (_, __) => const HomeScreen()),
      GoRoute(
        path: RouteNames.paywall,
        builder: (_, state) => PaywallScreen(reason: state.extra as String?),
      ),
      GoRoute(
        path: RouteNames.premiumSuccess,
        builder: (_, state) => PremiumSuccessScreen(
          source: (state.extra as PremiumSuccessSource?) ??
              PremiumSuccessSource.purchase,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  if (reason != null) {
    // extra 付きで開き直す（初期表示から reason を持たせる）。
    router.go(RouteNames.paywall, extra: reason);
  }
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

List<Override> _rcOverrides(FakeRevenueCatService rc,
        {UserRepository? users, AnalyticsService? analytics}) =>
    [
      revenueCatServiceProvider.overrideWithValue(rc),
      if (users != null) userRepositoryProvider.overrideWithValue(users),
      if (analytics != null)
        analyticsServiceProvider.overrideWithValue(analytics),
    ];

void main() {
  tearDown(() {
    MockData.instance.user = MockData.instance.user.copyWith(plan: 'free');
  });

  group('特典比較（§27）', () {
    test('比較値は UsageLimits / PlanLimits から導出する', () {
      final rows = PremiumBenefits.comparison;
      final map = {for (final r in rows) r.label: r};
      expect(map['クローゼット登録']!.freeValue, '${UsageLimits.freeMaxItems}件');
      expect(map['クローゼット登録']!.premiumValue, '${UsageLimits.premiumMaxItems}件');
      expect(map['購入予定メモ']!.freeValue, '${UsageLimits.freeMaxPurchaseMemos}件');
      expect(map['購入予定メモ']!.premiumValue,
          '${UsageLimits.premiumMaxPurchaseMemos}件');
      expect(map['AIコーデ提案']!.freeValue, '1日1回');
      expect(map['AIコーデ提案']!.premiumValue, '1日10回');
      expect(map['広告']!.freeValue, 'あり');
      expect(map['広告']!.premiumValue, 'なし');
    });

    testWidgets('30 / 1000・20 / 200・1日1回 / 1日10回・広告あり / なしを表示する',
        (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(
              plans: const [FakeRevenueCatService.monthly])));

      expect(find.byKey(PaywallComparison.listKey), findsOneWidget);
      expect(find.text('30件'), findsOneWidget);
      expect(find.text('1000件'), findsOneWidget);
      expect(find.text('20件'), findsOneWidget);
      expect(find.text('200件'), findsOneWidget);
      expect(find.text('1日1回'), findsOneWidget);
      expect(find.text('1日10回'), findsOneWidget);
      expect(find.text('あり'), findsOneWidget);
      expect(find.text('なし'), findsOneWidget);
    });

    testWidgets('禁止文言を表示しない', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(plans: const [
            FakeRevenueCatService.monthly,
            FakeRevenueCatService.annual,
          ])));

      for (final banned in [
        '無制限',
        '診断',
        '金額分析',
        'コスパ',
        '7日間',
        '週間',
        '無料トライアル',
        'お得',
      ]) {
        expect(find.textContaining(banned), findsNothing, reason: banned);
      }
      // 共有カードは無料でも使えるため Premium 専用として出さない
      expect(find.textContaining('共有カード'), findsNothing);
    });

    test('Premium 特典の要約にも禁止文言が入らない', () {
      final all = [
        ...PremiumBenefits.premiumHighlights,
        ...PremiumBenefits.comparison
            .expand((b) => [b.label, b.freeValue, b.premiumValue]),
      ].join('\n');
      for (final banned in ['無制限', '診断', '金額分析', '7日間', 'トライアル']) {
        expect(all.contains(banned), isFalse, reason: banned);
      }
    });
  });

  group('制限理由（§27 / §3）', () {
    testWidgets('reason があれば案内カードを出し、なければ出さない', (tester) async {
      await _pumpPaywall(tester,
          reason: '無料プランの登録上限（30点）に達しています。',
          overrides: _rcOverrides(FakeRevenueCatService()));
      expect(find.byKey(PaywallReasonCard.reasonKey), findsOneWidget);
      expect(find.textContaining('登録上限'), findsWidgets);

      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService()));
      expect(find.byKey(PaywallReasonCard.reasonKey), findsNothing);
    });

    test('reason は安全な分類へ変換される', () {
      expect(
          classifyPaywallReason('無料プランの登録上限（30点）に達しています。').value, 'item_limit');
      expect(classifyPaywallReason('無料プランでは購入予定メモを20件まで保存できます。').value,
          'purchase_memo_limit');
      expect(classifyPaywallReason('本日のAIコーデ提案の上限に達しました').value, 'ai_credit');
      expect(classifyPaywallReason('今月の共有カードの上限に達しました').value, 'share_limit');
      expect(classifyPaywallReason(null).value, 'unknown');
      expect(classifyPaywallReason('').value, 'unknown');
    });

    testWidgets('analytics へ reason 全文を送らない', (tester) async {
      const reason = '無料プランの登録上限（30点）に達しています。不要なアイテムを削除してください。';
      late _RecordingAnalytics analytics;
      await _pumpPaywall(tester, reason: reason, overrides: [
        revenueCatServiceProvider.overrideWithValue(FakeRevenueCatService()),
        analyticsServiceProvider.overrideWith((ref) {
          analytics =
              _RecordingAnalytics(ref.read(analyticsRepositoryProvider));
          return analytics;
        }),
      ]);

      final viewed = analytics.named(AppEvents.paywallViewed).single;
      expect(viewed.props['reason'], 'item_limit');
      for (final e in analytics.events) {
        expect(
            e.props.values.any((v) => v.toString().contains('登録上限')), isFalse,
            reason: e.name);
      }
    });
  });

  group('Offering 状態（§28）', () {
    testWidgets('loading はスケルトンを出し、購入CTAを無効にする', (tester) async {
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider
            .overrideWithValue(FakeRevenueCatService(plans: const [])),
        // 解決しない Future で loading を固定する。
        offeringsProvider
            .overrideWith((ref) => Completer<List<RcPlan>>().future),
      ]);
      expect(find.text('プラン情報を読み込んでいます'), findsOneWidget);
      expect(find.byType(PaywallPlanSkeleton), findsNWidgets(2));
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byKey(PaywallScreen.purchaseButtonKey),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
    });

    testWidgets('error は再取得ボタンを出す', (tester) async {
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider.overrideWithValue(FakeRevenueCatService()),
        offeringsProvider
            .overrideWith((ref) => Future<List<RcPlan>>.error('x')),
      ]);
      expect(find.text('プラン情報を取得できませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.byKey(PaywallScreen.offeringRetryKey), findsOneWidget);
    });

    testWidgets('RevenueCat 利用不可では購入・復元とも無効', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(
              FakeRevenueCatService(available: false, plans: const [])));

      expect(find.text('現在、購入手続きを開始できません'), findsOneWidget);
      final purchase = tester.widget<FilledButton>(find.descendant(
        of: find.byKey(PaywallScreen.purchaseButtonKey),
        matching: find.byType(FilledButton),
      ));
      expect(purchase.onPressed, isNull);
      final restore =
          tester.widget<TextButton>(find.byKey(PaywallScreen.restoreButtonKey));
      expect(restore.onPressed, isNull);
    });

    testWidgets('価格・期間はストア取得値をそのまま表示する', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(plans: const [
            FakeRevenueCatService.monthly,
            FakeRevenueCatService.annual,
          ])));
      expect(find.text('¥480'), findsOneWidget);
      expect(find.text('¥3,800'), findsOneWidget);
      expect(find.text('毎月更新'), findsOneWidget);
      expect(find.text('1年ごとに更新'), findsOneWidget);
    });

    test('Paywall のソースに価格・割引・trial のハードコードがない', () {
      // 文字列リテラル内のみを検査する（コメントでの言及は許容）。
      final banned =
          RegExp(r"'[^'\n]*(¥|\$[0-9]|割引|トライアル|税込|税抜|か月分|ヶ月分)[^'\n]*'");
      for (final path in [
        'lib/features/billing/screens/paywall_screen.dart',
        'lib/features/billing/widgets/paywall_parts.dart',
        'lib/features/billing/premium_benefits.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(banned.hasMatch(src), isFalse, reason: path);
        // 年額÷12 の月額換算をしない
        expect(src.contains('/ 12'), isFalse, reason: path);
        expect(src.contains('periodType'), isFalse, reason: path);
      }
    });
  });

  group('プラン選択（§28 / §7）', () {
    testWidgets('annual があれば初期選択される', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(plans: const [
            FakeRevenueCatService.monthly,
            FakeRevenueCatService.annual,
          ])));
      final annual = tester.widget<PaywallPlanCard>(
          find.byKey(PaywallPlanCard.cardKey('annual')));
      final monthly = tester.widget<PaywallPlanCard>(
          find.byKey(PaywallPlanCard.cardKey('monthly')));
      expect(annual.selected, isTrue);
      expect(annual.recommended, isTrue);
      expect(monthly.selected, isFalse);
      expect(find.text('Premiumを始める'), findsOneWidget);
    });

    testWidgets('monthly のみなら monthly が初期選択', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(
              plans: const [FakeRevenueCatService.monthly])));
      final monthly = tester.widget<PaywallPlanCard>(
          find.byKey(PaywallPlanCard.cardKey('monthly')));
      expect(monthly.selected, isTrue);
      expect(monthly.recommended, isFalse);
      expect(find.byKey(PaywallPlanCard.cardKey('annual')), findsNothing);
    });

    testWidgets('ユーザー選択は rebuild で戻らない', (tester) async {
      final rc = FakeRevenueCatService(plans: const [
        FakeRevenueCatService.monthly,
        FakeRevenueCatService.annual,
      ]);
      await _pumpPaywall(tester, overrides: _rcOverrides(rc));

      await tester.tap(find.byKey(PaywallPlanCard.cardKey('monthly')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PaywallPlanCard>(
                find.byKey(PaywallPlanCard.cardKey('monthly')))
            .selected,
        isTrue,
      );

      // 再描画しても annual へ戻らない
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PaywallPlanCard>(
                find.byKey(PaywallPlanCard.cardKey('monthly')))
            .selected,
        isTrue,
      );
    });

    testWidgets('プランがなければ購入CTAは「プランを選択してください」で無効', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(plans: const [])));
      expect(find.text('プランを選択してください'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byKey(PaywallScreen.purchaseButtonKey),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
    });
  });

  group('購入結果（§28 / §9〜§12）', () {
    Future<FakeRevenueCatService> pumpWith(
      WidgetTester tester,
      PurchaseOutcome outcome, {
      String plan = 'free',
      _RecordingAnalytics? analytics,
      UserRepository? users,
    }) async {
      final rc = FakeRevenueCatService(
        plans: const [
          FakeRevenueCatService.monthly,
          FakeRevenueCatService.annual
        ],
        purchaseOutcome: outcome,
      );
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider.overrideWithValue(rc),
        if (users != null) userRepositoryProvider.overrideWithValue(users),
        if (analytics != null)
          analyticsServiceProvider.overrideWithValue(analytics),
      ]);
      return rc;
    }

    testWidgets('cancelled はエラーを出さず選択を維持する', (tester) async {
      await pumpWith(tester, PurchaseOutcome.cancelled);
      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();

      expect(find.byKey(PaywallScreen.errorTextKey), findsNothing);
      expect(find.byType(PremiumSuccessScreen), findsNothing);
      expect(
        tester
            .widget<PaywallPlanCard>(
                find.byKey(PaywallPlanCard.cardKey('annual')))
            .selected,
        isTrue,
      );
    });

    testWidgets('pending は保留カードを出し、完了画面へ進まない', (tester) async {
      await pumpWith(tester, PurchaseOutcome.pending);
      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();

      expect(find.byKey(PaywallScreen.pendingNoticeKey), findsOneWidget);
      expect(find.text('購入手続きが保留中です'), findsOneWidget);
      expect(find.text('ストアで手続きが完了するとPremiumが反映されます。'), findsOneWidget);
      expect(find.byType(PremiumSuccessScreen), findsNothing);
      // 閉じる・復元は使える
      expect(find.byKey(PaywallCloseBar.closeKey), findsOneWidget);
      expect(find.byKey(PaywallScreen.restoreButtonKey), findsOneWidget);
    });

    testWidgets('失敗種別ごとに安全な文言を出す', (tester) async {
      const cases = {
        PurchaseOutcome.network: '通信環境を確認して、もう一度お試しください',
        PurchaseOutcome.storeUnavailable: '現在、購入手続きを開始できません',
        PurchaseOutcome.productUnavailable: '現在、購入手続きを開始できません',
        PurchaseOutcome.configuration: '現在、購入手続きを開始できません',
        PurchaseOutcome.notAllowed: 'この端末では購入が許可されていません',
        PurchaseOutcome.alreadyOwned: 'すでに購入済みです。「購入を復元」をお試しください',
        PurchaseOutcome.unknown: '購入できませんでした。もう一度お試しください',
      };
      for (final e in cases.entries) {
        expect(PaywallScreen.purchaseErrorText(e.key), e.value,
            reason: e.key.name);
      }

      await pumpWith(tester, PurchaseOutcome.network);
      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(PaywallScreen.errorTextKey), findsOneWidget);
      expect(find.text('通信環境を確認して、もう一度お試しください'), findsOneWidget);
    });

    testWidgets('成功 → Supabase の Premium 反映を確認してから完了画面へ', (tester) async {
      final users = _StubUserRepository(plan: 'free');
      final rc = await pumpWith(tester, PurchaseOutcome.success, users: users);

      // 購入完了時点でサーバー側が premium になったとみなす
      users.plan = 'premium';
      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();

      expect(rc.purchaseCalls, 1);
      expect(find.byType(PremiumSuccessScreen), findsOneWidget);
      expect(find.text('Premiumになりました'), findsOneWidget);
    });

    testWidgets('反映を確認できないときは完了画面へ進まず確認カードを出す', (tester) async {
      final users = _StubUserRepository(plan: 'free');
      await pumpWith(tester, PurchaseOutcome.success, users: users);

      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(PremiumSuccessScreen), findsNothing);
      expect(find.byKey(PaywallScreen.syncNoticeKey), findsOneWidget);
      expect(find.text('購入は完了しています'), findsOneWidget);
      expect(find.text('Premiumの反映に少し時間がかかっています。'), findsOneWidget);
      expect(find.text('もう一度確認'), findsOneWidget);
      expect(find.text('設定へ戻る'), findsOneWidget);
      // 「Premiumになりました」と断定しない
      expect(find.text('Premiumになりました'), findsNothing);

      // 反映後に「もう一度確認」で完了画面へ進める
      users.plan = 'premium';
      await tester.tap(find.text('もう一度確認'));
      await tester.pumpAndSettle();
      expect(find.byType(PremiumSuccessScreen), findsOneWidget);
    });

    testWidgets('成功 analytics は1回だけ記録する', (tester) async {
      // 画面表示時点は Free（Premium だと購入CTAが出ない）。
      final users = _StubUserRepository(plan: 'free');
      late _RecordingAnalytics analytics;
      final rc = FakeRevenueCatService(
        plans: const [FakeRevenueCatService.annual],
        purchaseOutcome: PurchaseOutcome.success,
      );
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider.overrideWithValue(rc),
        userRepositoryProvider.overrideWithValue(users),
        analyticsServiceProvider.overrideWith((ref) {
          analytics =
              _RecordingAnalytics(ref.read(analyticsRepositoryProvider));
          return analytics;
        }),
      ]);
      // 購入完了時点でサーバー側が premium になったとみなす。
      users.plan = 'premium';
      await tester.tap(find.byKey(PaywallScreen.purchaseButtonKey));
      await tester.pumpAndSettle();

      expect(analytics.named(AppEvents.purchaseSucceeded).length, 1);
      expect(
          analytics
              .named(AppEvents.premiumSyncConfirmed)
              .single
              .props['confirmed'],
          isTrue);
      // 価格文字列・レシート等は送っていない
      for (final e in analytics.events) {
        for (final v in e.props.values) {
          expect(v.toString().contains('¥'), isFalse, reason: e.name);
        }
      }
    });
  });

  group('復元（§29 / §15）', () {
    testWidgets('noEntitlement では完了画面へ進まない', (tester) async {
      final rc = FakeRevenueCatService(
        plans: const [FakeRevenueCatService.monthly],
        restoreOutcome: PurchaseOutcome.noEntitlement,
      );
      await _pumpPaywall(tester, overrides: _rcOverrides(rc));
      await tester.tap(find.byKey(PaywallScreen.restoreButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(PremiumSuccessScreen), findsNothing);
      expect(find.text('復元できる購入が見つかりませんでした'), findsOneWidget);
    });

    testWidgets('成功 → Premium 確認後に復元用の完了画面を出す', (tester) async {
      // 表示時点は Free（Premium 表示だと復元導線が出ない）。
      final users = _StubUserRepository(plan: 'free');
      final rc = FakeRevenueCatService(
        plans: const [FakeRevenueCatService.monthly],
        restoreOutcome: PurchaseOutcome.success,
      );
      await _pumpPaywall(tester, overrides: _rcOverrides(rc, users: users));
      users.plan = 'premium';
      await tester.tap(find.byKey(PaywallScreen.restoreButtonKey));
      await tester.pumpAndSettle();

      expect(rc.restoreCalls, 1);
      expect(find.text('購入を復元しました'), findsOneWidget);
      expect(find.text('Premiumの利用を再開できます。'), findsOneWidget);
    });
  });

  group('課金完了画面（§29 / §14）', () {
    Future<void> pumpSuccess(
      WidgetTester tester,
      PremiumSuccessSource source, {
      bool withHome = true,
    }) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        initialLocation: RouteNames.premiumSuccess,
        routes: [
          if (withHome)
            GoRoute(
                path: RouteNames.home, builder: (_, __) => const HomeScreen()),
          GoRoute(
            path: RouteNames.premiumSuccess,
            builder: (_, __) => PremiumSuccessScreen(source: source),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('特典と案内を表示し、再購入CTA・リワード広告を置かない', (tester) async {
      await pumpSuccess(tester, PremiumSuccessSource.purchase);
      for (final b in PremiumBenefits.premiumHighlights) {
        expect(find.text(b), findsOneWidget, reason: b);
      }
      expect(find.text('サブスクリプションは設定から管理できます'), findsOneWidget);
      expect(find.text('アプリに戻る'), findsOneWidget);
      expect(find.text('Premiumを始める'), findsNothing);
      expect(find.textContaining('広告を見て'), findsNothing);
      expect(find.textContaining('注文'), findsNothing);
      expect(find.textContaining('レシート'), findsNothing);
    });

    testWidgets('pop できないときはホームへ戻す', (tester) async {
      await pumpSuccess(tester, PremiumSuccessSource.purchase);
      await tester.tap(find.byKey(PremiumSuccessScreen.backButtonKey));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('320px・フォント1.5倍でも例外が出ない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        initialLocation: RouteNames.premiumSuccess,
        routes: [
          GoRoute(
            path: RouteNames.premiumSuccess,
            builder: (_, __) => const PremiumSuccessScreen(
                source: PremiumSuccessSource.restore),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Premium 利用中（§23）', () {
    testWidgets('購入CTA・プランカード・リワード広告を出さない', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(
            FakeRevenueCatService(plans: const [
              FakeRevenueCatService.monthly,
              FakeRevenueCatService.annual,
            ]),
            users: _StubUserRepository(plan: 'premium'),
          ));

      expect(find.byKey(PaywallScreen.premiumActiveKey), findsOneWidget);
      expect(find.text('Premiumをご利用中です'), findsOneWidget);
      expect(find.byKey(PaywallScreen.purchaseButtonKey), findsNothing);
      expect(find.byKey(PaywallPlanCard.cardKey('annual')), findsNothing);
      expect(find.byKey(PaywallScreen.rewardSectionKey), findsNothing);
      expect(find.text('設定へ戻る'), findsOneWidget);
      expect(find.text('サブスクリプションを管理'), findsOneWidget);
    });

    testWidgets('profile 取得中は Free 向け Paywall を出さない', (tester) async {
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider.overrideWithValue(FakeRevenueCatService()),
        currentProfileProvider
            .overrideWith((ref) => Completer<UserProfile?>().future),
      ]);
      expect(find.byKey(PaywallScreen.purchaseButtonKey), findsNothing);
      expect(find.text('CLOSETTA Premium'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('profile 取得失敗では購入を開始させない', (tester) async {
      await _pumpPaywall(tester, overrides: [
        revenueCatServiceProvider.overrideWithValue(FakeRevenueCatService()),
        currentProfileProvider
            .overrideWith((ref) => Future<UserProfile?>.error('x')),
      ]);
      expect(find.text('ご利用状況を確認できませんでした'), findsOneWidget);
      expect(find.byKey(PaywallScreen.purchaseButtonKey), findsNothing);
    });
  });

  group('法務・レスポンシブ（§22 / §25）', () {
    testWidgets('自動更新説明と法務リンクを出す', (tester) async {
      await _pumpPaywall(tester,
          overrides: _rcOverrides(FakeRevenueCatService(
              plans: const [FakeRevenueCatService.monthly])));
      expect(
          find.textContaining('サブスクリプションは選択した期間ごとに自動更新されます。'), findsOneWidget);
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsOneWidget);
    });

    testWidgets('320px・フォント1.5倍でも Overflow しない', (tester) async {
      await _pumpPaywall(
        tester,
        reason: '無料プランの登録上限（30点）に達しています。不要なアイテムを削除してください。',
        overrides: _rcOverrides(FakeRevenueCatService(plans: const [
          FakeRevenueCatService.monthly,
          FakeRevenueCatService.annual,
        ])),
        size: const Size(320, 4200),
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('長い価格文字列でも Overflow しない', (tester) async {
      const longMonthly = RcPlan(
        id: 'monthly',
        title: '月額',
        priceString: 'US\$12,345,678.90 / month (includes tax)',
        periodLabel: '毎月更新（自動更新・いつでも解約できます）',
      );
      await _pumpPaywall(tester,
          overrides:
              _rcOverrides(FakeRevenueCatService(plans: const [longMonthly])),
          size: const Size(320, 3000));
      expect(tester.takeException(), isNull);
    });
  });
}
