import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/shared/widgets/closetta_category_chips.dart';
import 'package:closetta/shared/widgets/closetta_search_bar.dart';
import 'package:closetta/features/closet/widgets/wardrobe_item_card.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-2：クローゼット一覧（検索・カテゴリチップ・絞り込み・並び替え・空状態）。
/// データ層は mock（10件）。
/// 遷移先を差し替えた最小ルーター（詳細・登録フォームの実体には依存しない）。
GoRouter _router() => GoRouter(
      initialLocation: RouteNames.closet,
      routes: [
        GoRoute(
            path: RouteNames.closet, builder: (_, __) => const ClosetScreen()),
        GoRoute(
            path: RouteNames.itemDetail,
            builder: (_, state) =>
                Scaffold(body: Text('detail:${state.extra}'))),
        GoRoute(
            path: RouteNames.itemForm,
            builder: (_, __) => const Scaffold(body: Text('itemForm'))),
        GoRoute(
            path: RouteNames.paywall,
            builder: (_, state) =>
                Scaffold(body: Text('paywall:${state.extra}'))),
      ],
    );

Widget _app({List<Override> overrides = const []}) => ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(routerConfig: _router()),
    );

Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(_app(overrides: overrides));
  await tester.pumpAndSettle();
}

Finder _card(String name) => find.widgetWithText(WardrobeItemCard, name);

void main() {
  group('基本表示', () {
    testWidgets('ヘッダー・検索欄・カテゴリチップ・絞り込み/並び替えが出る', (tester) async {
      await _pump(tester);

      expect(find.text('クローゼット'), findsOneWidget);
      expect(find.text('10件のアイテム'), findsOneWidget);
      expect(find.byType(ClosettaSearchBar), findsOneWidget);
      expect(find.byType(ClosettaCategoryChips), findsOneWidget);
      expect(find.byKey(const Key('closetFilterButton')), findsOneWidget);
      expect(find.byKey(const Key('closetSortButton')), findsOneWidget);
      // 並び替えの初期値
      expect(find.text('新しい順'), findsOneWidget);
      // AppBar は使わない（背景と地続き・戻るボタンなし）
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('2列グリッドでアイテムカードが並ぶ', (tester) async {
      await _pump(tester);

      final grid = tester.widget<GridView>(find.byType(GridView));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 2);
      expect(_card('白ブラウス'), findsOneWidget);
    });

    testWidgets('追加FABが「アイテムを追加」で表示される', (tester) async {
      await _pump(tester);
      expect(
          find.widgetWithText(FloatingActionButton, 'アイテムを追加'), findsOneWidget);
    });
  });

  group('遷移・追加導線（§8・§10）', () {
    testWidgets('カードタップで詳細画面へ遷移する', (tester) async {
      await _pump(tester);

      await tester.tap(_card('白ブラウス'));
      await tester.pumpAndSettle();

      expect(find.textContaining('detail:'), findsOneWidget);
    });

    testWidgets('上限未達なら追加FABで登録画面へ進む', (tester) async {
      await _pump(tester, overrides: [
        usageSummaryProvider.overrideWith((ref) async => const UsageSummary(
              itemCount: 10,
              imageCount: 0,
              storageBytes: 0,
              maxItems: 30,
              maxStorageBytes: 1000,
              isPremium: false,
              plan: 'free',
            )),
      ]);

      await tester.tap(find.widgetWithText(FloatingActionButton, 'アイテムを追加'));
      await tester.pumpAndSettle();

      expect(find.text('itemForm'), findsOneWidget);
    });

    testWidgets('上限到達なら Paywall へ遷移する（利用上限判定を通る）', (tester) async {
      await _pump(tester, overrides: [
        usageSummaryProvider.overrideWith((ref) async => const UsageSummary(
              itemCount: 30,
              imageCount: 0,
              storageBytes: 0,
              maxItems: 30,
              maxStorageBytes: 1000,
              isPremium: false,
              plan: 'free',
            )),
      ]);

      await tester.tap(find.widgetWithText(FloatingActionButton, 'アイテムを追加'));
      await tester.pumpAndSettle();

      expect(find.textContaining('paywall:'), findsOneWidget);
      expect(find.textContaining('登録上限'), findsOneWidget);
      expect(find.text('itemForm'), findsNothing);
    });
  });

  group('複数選択機能の廃止（§2）', () {
    testWidgets('「選択」ボタン・全選択・選択中AppBar・一括削除が存在しない', (tester) async {
      await _pump(tester);

      expect(find.text('選択'), findsNothing);
      expect(find.text('全選択'), findsNothing);
      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.textContaining('削除（'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });

    testWidgets('カードを長押ししても選択モードに入らない', (tester) async {
      await _pump(tester);

      await tester.longPress(find.byType(WardrobeItemCard).first);
      await tester.pumpAndSettle();

      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.byIcon(Icons.circle_outlined), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('カードは選択用のチェック表示を持たない', (tester) async {
      await _pump(tester);
      // WardrobeItemCard は選択状態を表す API を持たない
      final card =
          tester.widget<WardrobeItemCard>(find.byType(WardrobeItemCard).first);
      expect(card.item.id, isNotEmpty);
      expect(find.byType(Checkbox), findsNothing);
    });
  });

  group('検索（§5）', () {
    testWidgets('アイテム名で検索すると絞り込まれ、件数が更新される', (tester) async {
      await _pump(tester);

      await tester.enterText(find.byType(TextField), '黒パンツ');
      await tester.pumpAndSettle();

      expect(_card('黒パンツ'), findsOneWidget);
      expect(_card('白ブラウス'), findsNothing);
      expect(find.text('10件中 1件を表示'), findsOneWidget);
    });

    testWidgets('クリアボタンで全件へ戻る', (tester) async {
      await _pump(tester);

      await tester.enterText(find.byType(TextField), '黒パンツ');
      await tester.pumpAndSettle();
      expect(_card('白ブラウス'), findsNothing);

      await tester.tap(find.byKey(ClosettaSearchBar.clearKey));
      await tester.pumpAndSettle();

      expect(_card('白ブラウス'), findsOneWidget);
      expect(find.text('10件'), findsOneWidget);
    });
  });

  group('カテゴリチップ（§6）', () {
    testWidgets('チップで絞り込まれる', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(ClosettaCategoryChips.chipKey('トップス')));
      await tester.pumpAndSettle();

      expect(_card('白ブラウス'), findsOneWidget);
      expect(_card('黒パンツ'), findsNothing);
      expect(find.text('10件中 1件を表示'), findsOneWidget);
    });

    testWidgets('カテゴリ変更でサブカテゴリがリセットされる', (tester) async {
      await _pump(tester);

      // トップス → サブカテゴリ「シャツ」を適用
      await tester.tap(find.byKey(ClosettaCategoryChips.chipKey('トップス')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('シャツ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetFilterApply')));
      await tester.pumpAndSettle();
      expect(_card('白ブラウス'), findsOneWidget);

      // カテゴリをボトムスへ変更 → サブカテゴリが解除され、ボトムスが出る
      await tester.tap(find.byKey(ClosettaCategoryChips.chipKey('ボトムス')));
      await tester.pumpAndSettle();
      expect(_card('黒パンツ'), findsOneWidget);
    });

    testWidgets('「すべて」で解除できる', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(ClosettaCategoryChips.chipKey('トップス')));
      await tester.pumpAndSettle();
      expect(_card('黒パンツ'), findsNothing);

      await tester.tap(find.byKey(ClosettaCategoryChips.chipKey(null)));
      await tester.pumpAndSettle();
      expect(_card('黒パンツ'), findsOneWidget);
    });
  });

  group('ホームからのカテゴリ引き継ぎ（§6.1）', () {
    testWidgets('指定したカテゴリが選択状態で開く', (tester) async {
      await _pump(tester, overrides: [
        selectedCategoryProvider.overrideWith((ref) => '靴'),
      ]);

      expect(_card('白スニーカー'), findsOneWidget);
      expect(_card('白ブラウス'), findsNothing);
      expect(find.text('10件中 2件を表示'), findsOneWidget);
    });

    testWidgets('不正なカテゴリ値ではクラッシュせず「すべて」になる', (tester) async {
      await _pump(tester, overrides: [
        selectedCategoryProvider.overrideWith((ref) => '存在しないカテゴリ'),
      ]);

      expect(tester.takeException(), isNull);
      expect(find.text('10件'), findsOneWidget);
      expect(_card('白ブラウス'), findsOneWidget);
    });

    testWidgets('取り込み後は Provider を消費し、古い値が残らない', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state = '靴';

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: _router()),
      ));
      await tester.pumpAndSettle();

      expect(container.read(selectedCategoryProvider), isNull);
      // 画面内 State は保持されるので絞り込みは効いたまま
      expect(_card('白スニーカー'), findsOneWidget);
    });
  });

  group('絞り込み・並び替え（§7）', () {
    testWidgets('季節フィルターが動作する', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(const Key('closetFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('冬'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetFilterApply')));
      await tester.pumpAndSettle();

      // 冬アイテムのみ（モックの防寒具・アウター等）
      expect(find.textContaining('10件中'), findsOneWidget);
      expect(_card('日傘'), findsNothing);
    });

    testWidgets('閉じるだけでは条件が変わらない', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(const Key('closetFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('冬'));
      await tester.pumpAndSettle();
      // 適用せずシートを閉じる
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();

      expect(find.text('10件'), findsOneWidget);
    });

    testWidgets('並び替えを名前順に変更できる', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(const Key('closetSortButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetSortOption:name')));
      await tester.pumpAndSettle();

      expect(find.text('名前順'), findsOneWidget);
      expect(find.text('10件中 10件を表示'), findsOneWidget);
    });

    testWidgets('絞り込みシートの「条件をクリア」で解除される', (tester) async {
      await _pump(tester);

      await tester.tap(find.byKey(const Key('closetFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('冬'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetFilterApply')));
      await tester.pumpAndSettle();
      expect(find.textContaining('10件中'), findsOneWidget);

      await tester.tap(find.byKey(const Key('closetFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('closetFilterClear')));
      await tester.pumpAndSettle();

      expect(find.text('10件'), findsOneWidget);
    });
  });

  group('状態別UI（§11）', () {
    testWidgets('読み込み中はスケルトンを出し、真っ白にならない', (tester) async {
      await tester.pumpWidget(_app(overrides: [
        allItemsProvider
            .overrideWith((ref) => Completer<List<WardrobeItem>>().future),
      ]));
      await tester.pump();

      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(WardrobeItemCard), findsNothing);
    });

    testWidgets('登録0件で前向きな空状態と追加ボタンが出る', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => <WardrobeItem>[]),
      ]);

      expect(find.text('クローゼットをつくりましょう'), findsOneWidget);
      expect(find.text('まずは、よく着るアイテムを登録してみませんか？'), findsOneWidget);
      expect(find.byType(ClosettaEmptyState), findsOneWidget);
      // 検索・カテゴリUIは出さない
      expect(find.byType(ClosettaSearchBar), findsNothing);
      expect(find.byType(ClosettaCategoryChips), findsNothing);
    });

    testWidgets('検索結果0件の空状態と条件クリア', (tester) async {
      await _pump(tester);

      await tester.enterText(find.byType(TextField), 'zzz該当なしzzz');
      await tester.pumpAndSettle();

      expect(find.text('条件に合うアイテムがありません'), findsOneWidget);
      expect(find.text('検索ワードや絞り込み条件を変えてみてください。'), findsOneWidget);
      expect(find.text('クローゼットをつくりましょう'), findsNothing);

      await tester.tap(find.text('条件をクリア'));
      await tester.pumpAndSettle();
      expect(_card('白ブラウス'), findsOneWidget);
    });

    testWidgets('読み込み失敗で技術エラー全文を出さず、再読み込みを出す', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async =>
            throw Exception('PostgrestException: secret-detail')),
      ]);

      expect(find.text('クローゼットを読み込めませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.text('再読み込み'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('secret-detail'), findsNothing);
    });
  });

  group('レイアウト（§8・§12）', () {
    testWidgets('320px幅でも2列が破綻しない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester);

      final grid = tester.widget<GridView>(find.byType(GridView));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('クローゼット'), findsOneWidget);
    });

    testWidgets('画像が無いアイテムでもカードが破綻しない', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => [
              const WardrobeItem(
                id: 'x1',
                userId: 'u1',
                itemName: '画像なしアイテム',
                mainCategory: 'トップス',
              ),
            ]),
      ]);

      expect(_card('画像なしアイテム'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
