import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/closet/widgets/rose_wardrobe_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-3：CLOSETTA Rose 専用クローゼット。
void main() {
  tearDown(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'standard', plan: 'free');
  });

  void useRose({String plan = 'free'}) {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'closettaRose', plan: plan);
  }

  Widget app({List<Override> overrides = const []}) => ProviderScope(
        overrides: overrides,
        child: const MaterialApp(home: ClosetScreen()),
      );

  Future<void> pump(WidgetTester tester,
      {List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(overrides: overrides));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら RoseClosetView を表示する', (tester) async {
      useRose();
      await pump(tester);
      expect(find.byType(RoseClosetView), findsOneWidget);
      expect(find.text('あなたのクローゼット'), findsOneWidget);
    });

    testWidgets('standard では既存クローゼットのまま', (tester) async {
      await pump(tester);
      expect(find.byType(RoseClosetView), findsNothing);
      expect(find.text('あなたのクローゼット'), findsNothing);
      // 既存の件数表示
      expect(find.text('${MockData.instance.items.length}件'), findsOneWidget);
    });
  });

  group('基本表示と上限', () {
    testWidgets('Free は n / 30 点・FAB・検索・グリッドが表示される', (tester) async {
      useRose();
      await pump(tester);
      final count = MockData.instance.items.length;
      expect(find.text('$count / 30 点'), findsOneWidget);
      expect(find.text('服を追加'), findsOneWidget);
      expect(find.text('選択'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(RoseWardrobeCard), findsWidgets);
    });

    testWidgets('Premium は n / 1000 点', (tester) async {
      useRose(plan: 'premium');
      await pump(tester);
      final count = MockData.instance.items.length;
      expect(find.text('$count / 1000 点'), findsOneWidget);
    });
  });

  group('検索・フィルタ', () {
    testWidgets('名前検索で絞り込み・条件をクリアで復帰・選択解除', (tester) async {
      useRose();
      await pump(tester);
      // 選択モードに入ってから検索 → 選択解除される（§8）
      await tester.tap(find.text('選択'));
      await tester.pumpAndSettle();
      expect(find.text('0件選択中'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ブラウス');
      await tester.pumpAndSettle();
      // 選択モード解除・絞り込み表示
      expect(find.text('0件選択中'), findsNothing);
      expect(find.textContaining('件を表示'), findsOneWidget);
      expect(find.text('条件をクリア'), findsOneWidget);
      expect(find.byType(RoseWardrobeCard), findsOneWidget); // 白ブラウスのみ

      await tester.tap(find.text('条件をクリア'));
      await tester.pumpAndSettle();
      expect(find.text('条件をクリア'), findsNothing);
      expect(find.byType(RoseWardrobeCard), findsWidgets);
    });

    testWidgets('検索結果0件は専用の空状態（登録0件とは別）', (tester) async {
      useRose();
      await pump(tester);
      await tester.enterText(find.byType(TextField), '存在しないアイテムzzz');
      await tester.pumpAndSettle();
      expect(find.text('条件に合うアイテムが見つかりません'), findsOneWidget);
      expect(find.text('検索や絞り込み条件を変更してみてください'), findsOneWidget);
      expect(find.text('まだアイテムがありません'), findsNothing);
    });
  });

  group('空状態（登録0件）', () {
    testWidgets('登録0件は専用表示と登録CTA', (tester) async {
      useRose();
      await pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => const <WardrobeItem>[]),
      ]);
      expect(find.text('まだアイテムがありません'), findsOneWidget);
      expect(
          find.text('お気に入りの服を登録して、AIコーデを始めましょう'), findsOneWidget);
      expect(find.text('最初のアイテムを登録'), findsOneWidget);
      // 選択ボタンは出ない
      expect(find.text('選択'), findsNothing);
    });
  });

  group('選択モード', () {
    testWidgets('長押しで選択モード＋選択、タップで解除、0件でキャンセル可能',
        (tester) async {
      useRose();
      await pump(tester);
      await tester.longPress(find.byType(RoseWardrobeCard).first);
      await tester.pumpAndSettle();
      expect(find.text('1件選択中'), findsOneWidget);

      // タップで解除 → 0件
      await tester.tap(find.byType(RoseWardrobeCard).first);
      await tester.pumpAndSettle();
      expect(find.text('0件選択中'), findsOneWidget);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(find.text('クローゼット'), findsOneWidget);
      expect(find.text('服を追加'), findsOneWidget);
    });

    testWidgets('削除確認 → キャンセルで削除されない', (tester) async {
      useRose();
      await pump(tester);
      final before = MockData.instance.items.length;
      await tester.longPress(find.byType(RoseWardrobeCard).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除（1）'));
      await tester.pumpAndSettle();
      expect(find.text('選択した1件を削除しますか？'), findsOneWidget);
      await tester.tap(find.text('キャンセル').last);
      await tester.pumpAndSettle();
      expect(MockData.instance.items.length, before);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3 で overflow しない', (tester) async {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: ClosetScreen(),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
