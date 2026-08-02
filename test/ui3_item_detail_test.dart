import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/features/closet/screens/item_detail_screen.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-3 §28：アイテム詳細画面の固定ブランドUI。

const _item = WardrobeItem(
  id: 'd1',
  userId: 'u1',
  itemName: '白のリネンブラウス',
  mainCategory: 'トップス',
  subCategory: 'ブラウス',
  color: 'アイボリー',
  brand: 'デモブランド',
  material: 'リネン',
  purchasePrice: 5900,
  purchaseStoreMemo: '駅前のお店',
  conditionStatus: '新品',
  memo: '合わせやすい',
  season: ['春', '夏'],
  scene: ['通勤'],
  isWaterproof: true,
  wearCount: 3,
);

/// 削除・アーカイブが必ず失敗する Fake。
class _FailingRepository extends WardrobeRepository {
  @override
  Future<WardrobeItem?> fetchItem(String id) async => _item;

  @override
  Future<void> deleteItem(String id) =>
      Future.error(StateError('PostgrestException: secret-detail'));

  @override
  Future<void> archiveItem(String id) =>
      Future.error(StateError('PostgrestException: secret-detail'));
}

GoRouter _router() => GoRouter(
      initialLocation: '${RouteNames.itemDetail}/d1',
      routes: [
        GoRoute(
          path: '${RouteNames.itemDetail}/:id',
          builder: (_, state) =>
              ItemDetailScreen(itemId: state.pathParameters['id']!),
        ),
        GoRoute(
            path: RouteNames.itemForm,
            builder: (_, __) => const Scaffold(body: Text('itemForm'))),
        GoRoute(
            path: RouteNames.wearLog,
            builder: (_, state) =>
                Scaffold(body: Text('wearLog:${state.extra}'))),
      ],
    );

Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(routerConfig: _router()),
  ));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 150,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

List<Override> _withItem(WardrobeItem? item) => [
      itemDetailProvider.overrideWith((ref, id) async => item),
    ];

void main() {
  group('表示（§16〜§19）', () {
    testWidgets('画像・名前・カテゴリ・着用情報が表示される', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      expect(find.byType(WardrobeImage), findsOneWidget);
      // 画像が主役で縦に長いので、順に送りながら確認する。
      await _scrollTo(tester, find.text('白のリネンブラウス'));
      expect(find.text('白のリネンブラウス'), findsOneWidget);
      expect(find.text('トップス / ブラウス'), findsOneWidget);
      await _scrollTo(tester, find.text('着用回数'));
      expect(find.text('3回'), findsOneWidget);
      expect(find.text('着用回数'), findsOneWidget);
      expect(find.text('最終着用'), findsOneWidget);
      // AppBar は使わない
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('名前なしはメインカテゴリへフォールバックする', (tester) async {
      await _pump(tester,
          overrides: _withItem(const WardrobeItem(
            id: 'd2',
            userId: 'u1',
            mainCategory: 'バッグ',
          )));

      await _scrollTo(tester, find.text('未着用'));
      expect(find.text('バッグ'), findsWidgets);
      expect(find.text('未着用'), findsOneWidget);
    });

    testWidgets('季節・シーン・特徴がチップで表示される', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      await _scrollTo(tester, find.text('季節'));
      expect(find.widgetWithText(ClosettaChip, '春'), findsOneWidget);
      await _scrollTo(tester, find.text('シーン'));
      expect(find.widgetWithText(ClosettaChip, '通勤'), findsOneWidget);
      await _scrollTo(tester, find.text('アイテムの特徴'));
      expect(find.byType(ClosettaChip), findsWidgets);
    });

    testWidgets('値のある情報だけ情報行に出る', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      await _scrollTo(tester, find.text('基本情報'));
      expect(find.text('ブランド'), findsOneWidget);
      expect(find.text('デモブランド'), findsOneWidget);
      expect(find.text('リネン'), findsOneWidget);
      expect(find.text('駅前のお店'), findsOneWidget);
      // 値がない項目は出さない
      expect(find.text('柄'), findsNothing);
      expect(find.text('購入日'), findsNothing);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('情報が空なら情報カードを出さない', (tester) async {
      await _pump(tester,
          overrides: _withItem(const WardrobeItem(
            id: 'd3',
            userId: 'u1',
            mainCategory: 'バッグ',
          )));

      expect(find.text('基本情報'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('着用単価を一般UIへ復活させていない', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      expect(find.textContaining('円/回'), findsNothing);
      expect(find.textContaining('1回コスト'), findsNothing);
      expect(find.textContaining('コスパ'), findsNothing);
    });
  });

  group('主操作（§20）', () {
    testWidgets('編集ボタンで登録フォームへ遷移する', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      await _scrollTo(tester, find.text('編集する'));
      await tester.tap(find.text('編集する'));
      await tester.pumpAndSettle();

      expect(find.text('itemForm'), findsOneWidget);
    });

    testWidgets('着用を記録で対象アイテムを渡して遷移する', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      await _scrollTo(tester, find.text('着用を記録'));
      await tester.tap(find.text('着用を記録'));
      await tester.pumpAndSettle();

      expect(find.textContaining('wearLog:'), findsOneWidget);
      expect(find.textContaining('d1'), findsOneWidget);
    });

    testWidgets('共有カードのボタンがある', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      await _scrollTo(tester, find.text('共有カードを作る'));
      expect(find.text('共有カードを作る'), findsOneWidget);
    });
  });

  group('アーカイブ・削除（§21・§22）', () {
    Future<void> openMenu(WidgetTester tester, String label) async {
      await tester.tap(find.byTooltip('その他の操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('削除は確認ダイアログを出す', (tester) async {
      await _pump(tester, overrides: _withItem(_item));
      await openMenu(tester, '削除');

      expect(find.text('このアイテムを削除しますか？'), findsOneWidget);
      expect(find.text('着用記録も一緒に削除されます。この操作は元に戻せません。'), findsOneWidget);
      expect(find.text('削除する'), findsOneWidget);
      expect(find.text('キャンセル'), findsOneWidget);
    });

    testWidgets('削除キャンセルでは何も起きない', (tester) async {
      await _pump(tester, overrides: _withItem(_item));
      await openMenu(tester, '削除');

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemDetailScreen), findsOneWidget);
      expect(find.text('削除しました'), findsNothing);
    });

    testWidgets('アーカイブは確認してから実行する', (tester) async {
      await _pump(tester, overrides: _withItem(_item));
      await openMenu(tester, 'アーカイブ');

      expect(find.text('アーカイブしますか？'), findsOneWidget);
      expect(find.text('アーカイブする'), findsOneWidget);
    });

    testWidgets('削除失敗で画面を閉じず、例外全文も出さない', (tester) async {
      await _pump(tester, overrides: [
        wardrobeRepositoryProvider.overrideWithValue(_FailingRepository()),
      ]);
      await openMenu(tester, '削除');
      await tester.tap(find.text('削除する'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ItemDetailScreen), findsOneWidget);
      expect(find.text('削除できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('secret-detail'), findsNothing);
    });

    testWidgets('一括削除の導線は無い', (tester) async {
      await _pump(tester, overrides: _withItem(_item));

      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.textContaining('全選択'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });
  });

  group('状態別UI（§23）', () {
    testWidgets('読み込み中はスケルトンで真っ白にならない', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          itemDetailProvider
              .overrideWith((ref, id) => Completer<WardrobeItem?>().future),
        ],
        child: MaterialApp.router(routerConfig: _router()),
      ));
      await tester.pump();

      expect(find.byType(ListView), findsOneWidget);
      expect(find.byType(WardrobeImage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('読み込み失敗で例外全文を出さず再読み込みを出す', (tester) async {
      await _pump(tester, overrides: [
        itemDetailProvider.overrideWith(
            (ref, id) async => throw Exception('PostgrestException: secret')),
      ]);

      expect(find.text('アイテムを読み込めませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.text('再読み込み'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });

    testWidgets('アイテムが無い場合の案内が出る', (tester) async {
      await _pump(tester, overrides: _withItem(null));

      expect(find.text('アイテムが見つかりません'), findsOneWidget);
      expect(find.text('削除されたか、表示できなくなった可能性があります。'), findsOneWidget);
      expect(find.text('クローゼットへ戻る'), findsOneWidget);
    });
  });

  group('レスポンシブ（§25）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester, overrides: _withItem(_item));

      expect(tester.takeException(), isNull);
      expect(find.text('白のリネンブラウス'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester, overrides: _withItem(_item));

      expect(tester.takeException(), isNull);
      expect(find.byType(ItemDetailScreen), findsOneWidget);
    });
  });
}
