import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/billing/screens/paywall_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-6：CLOSETTA Rose 専用 Paywall。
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
      {String? reason, Size size = const Size(390, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: PaywallScreen(reason: reason)),
    ));
    await tester.pumpAndSettle();
  }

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

  group('プラン選択と購入CTA', () {
    testWidgets('未選択では disabled・選択でチェック＋有効化・購入はスタブ案内',
        (tester) async {
      useRose();
      await pump(tester);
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
      // 本番購入と誤認させない既存スタブ文言
      expect(find.textContaining('v1では課金はスタブです'), findsOneWidget);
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
    testWidgets('購入を復元はスタブ案内（成功と誤認させない）', (tester) async {
      useRose();
      await pump(tester);
      await tester.scrollUntilVisible(
        find.text('購入を復元'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('購入を復元'));
      await tester.pumpAndSettle();
      expect(find.textContaining('v1では課金はスタブです'), findsOneWidget);
    });

    testWidgets('利用規約・プライバシーは既存の準備中案内', (tester) async {
      useRose();
      await pump(tester);
      await tester.scrollUntilVisible(
        find.text('利用規約'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      await tester.tap(find.text('利用規約'));
      await tester.pumpAndSettle();
      expect(find.text('利用規約 は準備中です'), findsOneWidget);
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
