import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/ai_suggestion.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/features/ai_outfit/screens/ai_outfit_screen.dart';
import 'package:closetta/features/ai_outfit/widgets/rose_ai_outfit_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-5：CLOSETTA Rose 専用 AIコーデ結果ビュー。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  AiOutfitResult result({
    List<AiOutfitItem>? items,
    String weatherSummary = '晴れ・最高27℃',
    String caution = '',
  }) =>
      AiOutfitResult(
        outfitTitle: 'テストコーデ',
        weatherSummary: weatherSummary,
        items: items ??
            const [
              AiOutfitItem(itemId: 'm1', role: 'トップス', reason: '涼しい素材'),
              AiOutfitItem(itemId: 'm2', role: 'ボトムス', reason: '合わせやすい'),
            ],
        weatherPoint: '通気性のよい素材で快適に過ごせます',
        styleComment: '白×黒の定番配色です',
        caution: caution,
        score: 88,
      );

  Widget viewApp(AiOutfitResult r, {List<Override> overrides = const []}) =>
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RoseAiOutfitResultView(result: r, scene: '通勤'),
            ),
          ),
        ),
      );

  group('スキン分岐（生成フロー共有）', () {
    Future<void> generate(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: AiOutfitScreen())));
      await tester.pumpAndSettle();
      await tester.tap(find.text('コーデを提案してもらう'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
    }

    testWidgets('closettaRose なら Rose 結果ビュー＋「別のコーデを見る」',
        (tester) async {
      useRose();
      await generate(tester);
      expect(find.byType(RoseAiOutfitResultView), findsOneWidget);
      expect(find.text('このコーデのポイント'), findsOneWidget);
      expect(find.text('別のコーデを見る'), findsOneWidget);
      expect(find.text('もう1案'), findsNothing);
    });

    testWidgets('standard では既存結果カードのまま', (tester) async {
      await generate(tester);
      expect(find.byType(RoseAiOutfitResultView), findsNothing);
      expect(find.text('もう1案'), findsOneWidget);
      expect(find.text('このコーデのポイント'), findsNothing);
    });
  });

  group('条件サマリー', () {
    testWidgets('天気サマリーとシーンを表示する', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result()));
      await tester.pumpAndSettle();
      expect(find.text('晴れ・最高27℃'), findsOneWidget);
      expect(find.text('通勤'), findsOneWidget);
    });

    testWidgets('天気なしでも「天気情報なし」でクラッシュしない', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result(weatherSummary: '')));
      await tester.pumpAndSettle();
      expect(find.text('天気情報なし'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('所有アイテム検証・一覧', () {
    testWidgets('登録外 item_id は除外し、所有アイテムだけ表示する', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result(items: const [
        AiOutfitItem(itemId: 'm1', role: 'トップス', reason: ''),
        AiOutfitItem(itemId: 'unknown-999', role: '靴', reason: ''),
      ])));
      await tester.pumpAndSettle();
      // m1 = 白ブラウス（mock）だけが使用アイテムに出る
      expect(find.text('使用アイテム'), findsOneWidget);
      expect(find.text('白ブラウス'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('有効アイテム0件なら安全なエラー表示', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result(items: const [
        AiOutfitItem(itemId: 'unknown-1', role: '', reason: ''),
      ])));
      await tester.pumpAndSettle();
      expect(find.text('提案に使用したアイテムを確認できませんでした'), findsOneWidget);
      expect(find.text('もう一度生成してください'), findsOneWidget);
    });
  });

  group('warnings・クレジット', () {
    testWidgets('caution ありは表示・なしは非表示', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result(caution: '雨の可能性があります')));
      await tester.pumpAndSettle();
      expect(find.text('雨の可能性があります'), findsOneWidget);

      await tester.pumpWidget(viewApp(result(caution: '')));
      await tester.pumpAndSettle();
      expect(find.text('雨の可能性があります'), findsNothing);
    });

    testWidgets('クレジット残高を表示する', (tester) async {
      useRose();
      await tester.pumpWidget(viewApp(result()));
      await tester.pumpAndSettle();
      expect(find.text('AI残り ${MockData.instance.credit.total}回'),
          findsOneWidget);
    });

    testWidgets('クレジット loading は --（例外なし）', (tester) async {
      useRose();
      final never = Completer<CreditBalance>();
      await tester.pumpWidget(viewApp(result(), overrides: [
        creditBalanceProvider.overrideWith((ref) => never.future),
      ]));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('AI残り --'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・6アイテム・長文でも overflow しない', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      final many = AiOutfitResult(
        outfitTitle: 'とても長いタイトルのコーデ提案テストです',
        weatherSummary: '晴れときどきくもり・最高31.8℃/最低24.2℃・降水確率40%',
        items: [
          AiOutfitItem(itemId: 'm1', role: '', reason: '長い理由テキスト' * 5),
          const AiOutfitItem(itemId: 'm2', role: '', reason: ''),
          const AiOutfitItem(itemId: 'm3', role: '', reason: ''),
          const AiOutfitItem(itemId: 'm5', role: '', reason: ''),
          const AiOutfitItem(itemId: 'm7', role: '', reason: ''),
          const AiOutfitItem(itemId: 'm10', role: '', reason: ''),
        ],
        weatherPoint: '長文の天気ポイント。' * 10,
        styleComment: '長文のスタイルコメント。' * 10,
        caution: '注意点です。' * 8,
        score: 80,
      );
      await tester.pumpWidget(viewApp(many));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
