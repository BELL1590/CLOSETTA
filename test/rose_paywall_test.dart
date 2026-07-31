import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/subscription_state.dart';
import 'package:closetta/features/billing/screens/paywall_screen.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_revenuecat_service.dart';

/// Phase UI-6 / PROD-2：CLOSETTA Rose 専用 Paywall（RevenueCat 接続）。
void main() {
  tearDown(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'standard', plan: 'free');
  });

  void useRose({String plan = 'free'}) {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'closettaRose', plan: plan);
  }

  Future<void> pump(WidgetTester tester,
      {String? reason,
      Size size = const Size(390, 2400),
      List<Override> overrides = const []}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: PaywallScreen(reason: reason)),
    ));
    await tester.pumpAndSettle();
  }

  /// offerings を持つ Fake（月額・年額あり）で開くための override。
  List<Override> withOfferings(FakeRevenueCatService fake) => [
        revenueCatServiceProvider.overrideWithValue(fake),
        offeringsProvider.overrideWith((ref) async => fake.plans),
      ];

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose Paywall（価格ハードコードなし）',
        (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('服選びを、もっと自由に'), findsOneWidget);
      expect(find.text('Premiumを始める'), findsOneWidget);
      // 固定価格を表示しない（RevenueCat 未接続を明示）
      expect(find.text('¥480'), findsNothing);
      expect(find.text('¥3,800'), findsNothing);
      expect(find.text('価格情報を取得できませんでした'), findsNWidgets(2));
    });

    testWidgets('standard では既存 Paywall のまま（価格ハードコードなし・UI-8）',
        (tester) async {
      await pump(tester);
      expect(find.text('服選びを、もっと自由に'), findsNothing);
      expect(find.text('毎日のコーデ選びを、もっと自由に。'), findsOneWidget);
      // UI-8 文言監査：standard でも固定価格・無制限・週間コーデを出さない
      expect(find.text('¥480'), findsNothing);
      expect(find.text('¥3,800'), findsNothing);
      expect(find.text('価格情報を取得できませんでした'), findsNWidgets(2));
      expect(find.textContaining('無制限'), findsNothing);
      expect(find.text('7日間コーデ'), findsNothing);
    });
  });

  group('起点別説明', () {
    testWidgets('クローゼット上限', (tester) async {
      useRose();
      await pump(tester, reason: 'クローゼットの登録上限に達しました');
      expect(find.text('もっと服を登録できます'), findsOneWidget);
      expect(find.text('Premiumならクローゼットを1000件まで管理できます'),
          findsOneWidget);
    });

    testWidgets('購入メモ上限', (tester) async {
      useRose();
      await pump(tester, reason: '購入予定メモの上限に達しました');
      expect(find.text('購入メモをもっと保存できます'), findsOneWidget);
    });

    testWidgets('AIクレジット不足', (tester) async {
      useRose();
      await pump(tester, reason: 'AIクレジットが不足しています');
      expect(find.text('AIコーデをもっと楽しめます'), findsOneWidget);
    });

    testWidgets('不明起点は汎用コピー', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('クローゼット管理をもっと快適に'), findsOneWidget);
    });
  });

  group('特典（確定分のみ）', () {
    testWidgets('許可された特典だけ表示し、未実装特典を出さない', (tester) async {
      useRose();
      await pump(tester);
      for (final b in [
        'クローゼット1000件',
        '購入メモ200件',
        '広告なし',
        'AIコーデ利用枠アップ',
        'AI画像タグ付け上限アップ',
        '高度な通知設定',
        '全共有テンプレート',
      ]) {
        expect(find.text(b), findsOneWidget, reason: b);
      }
      // 禁止特典（既存スキンにはあるが Rose には出さない）
      for (final banned in ['服・小物登録無制限', '7日間コーデ', '詳細診断', '金額分析']) {
        expect(find.text(banned), findsNothing, reason: banned);
      }
      expect(find.textContaining('無制限'), findsNothing);
    });
  });

  group('offerings（価格取得）', () {
    testWidgets('未取得（キー未設定相当）は価格取得不可＋CTA disabled',
        (tester) async {
      useRose();
      // 既定（override なし）＝ Noop サービス相当（offerings 空）
      await pump(tester);
      expect(find.text('価格情報を取得できませんでした'), findsNWidgets(2));
      final button = tester.widget<ElevatedButton>(find.ancestor(
        of: find.text('Premiumを始める'),
        matching: find.byType(ElevatedButton),
      ));
      expect(button.onPressed, isNull);
      // ¥ 固定価格は出さない
      expect(find.text('¥480'), findsNothing);
    });

    testWidgets('取得できたらストアのローカライズ価格を表示', (tester) async {
      useRose();
      final fake = FakeRevenueCatService(plans: const [
        FakeRevenueCatService.monthly,
        FakeRevenueCatService.annual,
      ]);
      await pump(tester, overrides: withOfferings(fake));
      expect(find.text('¥480'), findsOneWidget);
      expect(find.text('¥3,800'), findsOneWidget);
      expect(find.text('価格情報を取得できませんでした'), findsNothing);
    });
  });

  group('プラン選択と購入CTA', () {
    testWidgets('未選択では disabled・選択で有効化・購入成功で実購入が呼ばれる',
        (tester) async {
      useRose();
      final fake = FakeRevenueCatService(plans: const [
        FakeRevenueCatService.monthly,
        FakeRevenueCatService.annual,
      ]);
      // 成功時は context.pop() するため GoRouter スタックを用意する。
      final router = GoRouter(initialLocation: '/paywall', routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(body: Text('HOME_DEST')),
            routes: [
              GoRoute(
                  path: 'paywall',
                  builder: (_, __) => const PaywallScreen()),
            ]),
      ]);
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: withOfferings(fake),
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      final button = tester.widget<ElevatedButton>(find.ancestor(
        of: find.text('Premiumを始める'),
        matching: find.byType(ElevatedButton),
      ));
      expect(button.onPressed, isNull); // 未選択 → disabled

      await tester.tap(find.text('年額'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsWidgets); // 選択チェック

      await tester.tap(find.text('Premiumを始める'));
      await tester.pumpAndSettle();
      // 実購入が呼ばれ、成功時は Paywall を閉じてホームへ戻る
      expect(fake.purchaseCalls, 1);
      expect(fake.lastPurchased?.id, 'annual');
      expect(find.text('HOME_DEST'), findsOneWidget);
    });

    testWidgets('ユーザーキャンセルはエラー表示しない', (tester) async {
      useRose();
      final fake = FakeRevenueCatService(
        plans: const [FakeRevenueCatService.monthly],
        purchaseOutcome: PurchaseOutcome.cancelled,
      );
      await pump(tester, overrides: withOfferings(fake));
      await tester.tap(find.text('月額'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Premiumを始める'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.purchaseCalls, 1);
      // 赤いエラー SnackBar を出さない
      expect(find.textContaining('購入できませんでした'), findsNothing);
    });

    testWidgets('Premium 利用中は購入CTAを出さず状態表示', (tester) async {
      useRose(plan: 'premium');
      await pump(tester);
      expect(find.text('Premium利用中'), findsOneWidget);
      expect(find.text('Premiumを始める'), findsNothing);
      expect(find.text('月額'), findsNothing);
      // 復元は Premium でも利用可能
      expect(find.text('購入を復元'), findsOneWidget);
    });
  });

  group('復元・法務リンク', () {
    testWidgets('購入を復元：復元対象なしは安全な案内（成功偽装なし）',
        (tester) async {
      useRose();
      final fake = FakeRevenueCatService(
          restoreOutcome: PurchaseOutcome.noEntitlement);
      await pump(tester, overrides: withOfferings(fake));
      await tester.scrollUntilVisible(
        find.text('購入を復元'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('購入を復元'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.restoreCalls, 1);
      expect(find.text('復元できる購入が見つかりませんでした'), findsOneWidget);
    });

    testWidgets('利用規約・プライバシー・特商法の導線がある（PROD-5）',
        (tester) async {
      useRose();
      await pump(tester);
      await tester.scrollUntilVisible(
        find.text('利用規約'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('特定商取引法に基づく表記'), findsOneWidget);
      // 準備中案内は廃止（本番の法務ページへ遷移する導線に置換）
      expect(find.text('利用規約 は準備中です'), findsNothing);
    });

    testWidgets('自動更新・解約説明を表示する', (tester) async {
      useRose();
      await pump(tester);
      expect(find.textContaining('自動更新されます'), findsOneWidget);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3 で overflow しない（プランは縦並び）',
        (tester) async {
      tester.view.physicalSize = const Size(320, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: PaywallScreen(reason: 'クローゼットの登録上限に達しました'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
