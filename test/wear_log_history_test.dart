import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/models/wear_log.dart';
import 'package:closetta/features/wear_log/screens/wear_log_history_screen.dart';
import 'package:closetta/features/wear_log/widgets/wear_log_parts.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-5 §28：記録タブ（履歴一覧・月グループ・詳細シート）。

final _owned = <WardrobeItem>[
  const WardrobeItem(
      id: 'm1',
      userId: 'u',
      itemName: '白ブラウス',
      mainCategory: 'トップス',
      wearCount: 3),
  const WardrobeItem(
      id: 'm2',
      userId: 'u',
      itemName: '黒パンツ',
      mainCategory: 'ボトムス',
      wearCount: 5),
  const WardrobeItem(
      id: 'm3',
      userId: 'u',
      itemName: '白スニーカー',
      mainCategory: '靴',
      wearCount: 2),
  const WardrobeItem(
      id: 'm4',
      userId: 'u',
      itemName: 'トートバッグ',
      mainCategory: 'バッグ',
      wearCount: 1),
  const WardrobeItem(
      id: 'm5',
      userId: 'u',
      itemName: 'マフラー',
      mainCategory: '防寒具',
      wearCount: 4),
  // 未着用 → 最近着ていない扱い
  const WardrobeItem(
      id: 'm9', userId: 'u', itemName: '未着用コート', mainCategory: 'アウター'),
];

WearLog _log({
  String id = 'wl1',
  required DateTime date,
  String? memo,
  String? outfitId,
  List<String> itemIds = const ['m1', 'm2', 'm3'],
}) =>
    WearLog(
      id: id,
      userId: 'u1',
      wornDate: date,
      memo: memo,
      outfitId: outfitId,
      itemIds: itemIds,
    );

GoRouter _router() => GoRouter(
      initialLocation: RouteNames.records,
      routes: [
        GoRoute(
            path: RouteNames.records,
            builder: (_, __) => const WearLogHistoryScreen()),
        GoRoute(
            path: RouteNames.wearLog,
            builder: (_, __) => const Scaffold(body: Text('wearLogForm'))),
        GoRoute(
            path: RouteNames.itemDetail,
            builder: (_, state) =>
                Scaffold(body: Text('itemDetail:${state.extra}'))),
      ],
    );

/// カードが縦に長いので、既定より高い画面で検証する。
void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(420 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      allItemsProvider.overrideWith((ref) async => _owned),
      ...overrides,
    ],
    child: MaterialApp.router(routerConfig: _router()),
  ));
  await tester.pumpAndSettle();
}

List<Override> _withLogs(List<WearLog> logs) =>
    [wearLogsProvider.overrideWith((ref) async => logs)];

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  group('月グループ・判定ロジック', () {
    test('月ごとにまとめ、各月内は取得順を維持する', () {
      final logs = [
        _log(id: 'a', date: DateTime(2026, 8, 2)),
        _log(id: 'b', date: DateTime(2026, 8, 1)),
        _log(id: 'c', date: DateTime(2026, 7, 30)),
      ];
      final groups = groupWearLogsByMonth(logs);

      expect(groups.length, 2);
      expect(groups.first.year, 2026);
      expect(groups.first.month, 8);
      expect(groups.first.logs.map((e) => e.id).toList(), ['a', 'b']);
      expect(groups.last.month, 7);
      expect(groups.last.logs.single.id, 'c');
    });

    test('未着用・30日以上前が「最近着ていない」', () {
      final now = DateTime(2026, 8, 2);
      const unworn = WardrobeItem(id: 'x', userId: 'u', mainCategory: 'トップス');
      final old = WardrobeItem(
        id: 'y',
        userId: 'u',
        mainCategory: 'トップス',
        wearCount: 2,
        lastWornDate: DateTime(2026, 6, 1),
      );
      final recent = WardrobeItem(
        id: 'z',
        userId: 'u',
        mainCategory: 'トップス',
        wearCount: 2,
        lastWornDate: DateTime(2026, 7, 31),
      );

      expect(isUnderusedItem(unworn, now: now), isTrue);
      expect(isUnderusedItem(old, now: now), isTrue);
      expect(isUnderusedItem(recent, now: now), isFalse);
    });
  });

  group('記録タブ（§3〜§7）', () {
    testWidgets('ヘッダーと記録追加CTAが表示される', (tester) async {
      await _pump(tester, overrides: _withLogs([]));

      expect(find.text('記録'), findsOneWidget);
      expect(find.text('着た日を残すと、手持ちの活用度が見えてきます'), findsOneWidget);
      expect(find.text('今日のコーデを記録'), findsOneWidget);
      expect(find.text('着たアイテムを選ぶだけで、着用回数も自動で更新されます'), findsOneWidget);
      expect(find.text('記録を追加'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('CTAから記録追加画面へ遷移する', (tester) async {
      await _pump(tester, overrides: _withLogs([]));

      await _tap(tester, find.text('記録を追加'));
      expect(find.text('wearLogForm'), findsOneWidget);
    });

    testWidgets('最近着ていないアイテムを表示する', (tester) async {
      await _pump(tester, overrides: _withLogs([]));

      expect(find.text('最近着ていないアイテム'), findsOneWidget);
      expect(find.text('未着用コート'), findsOneWidget);
    });

    testWidgets('対象0件ならセクションごと非表示', (tester) async {
      await _pump(tester, overrides: [
        ..._withLogs([]),
        allItemsProvider.overrideWith((ref) async => [
              WardrobeItem(
                id: 'a',
                userId: 'u',
                itemName: '最近着た服',
                mainCategory: 'トップス',
                wearCount: 3,
                lastWornDate: DateTime.now(),
              ),
            ]),
      ]);

      expect(find.text('最近着ていないアイテム'), findsNothing);
      expect(find.byType(UnderusedItemStrip), findsNothing);
    });

    testWidgets('月見出しごとに記録が並ぶ', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(id: 'a', date: DateTime(2026, 8, 2)),
            _log(id: 'b', date: DateTime(2026, 7, 30)),
          ]));

      await tester.scrollUntilVisible(find.text('2026年7月'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('着用の記録'), findsOneWidget);
      expect(find.text('2026年8月'), findsOneWidget);
      expect(find.text('2026年7月'), findsOneWidget);
      expect(find.text('8月2日（日）'), findsOneWidget);
      expect(find.text('7月30日（木）'), findsOneWidget);
    });
  });

  group('記録カード（§8）', () {
    testWidgets('日付・点数・画像・メモが表示される', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(date: DateTime(2026, 8, 2), memo: '友人とランチ'),
          ]));

      await tester.scrollUntilVisible(find.byType(WearLogHistoryCard), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('8月2日（日）'), findsOneWidget);
      expect(find.widgetWithText(ClosettaChip, '3点'), findsOneWidget);
      expect(find.text('友人とランチ'), findsOneWidget);
      expect(find.byType(WearLogThumbnailRow), findsWidgets);
    });

    testWidgets('outfitId なしでは「コーデから記録」を出さない', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([_log(date: DateTime(2026, 8, 2))]));
      await tester.scrollUntilVisible(find.byType(WearLogHistoryCard), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('コーデから記録'), findsNothing);
    });

    testWidgets('outfitId ありでは「コーデから記録」を出す', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides:
              _withLogs([_log(date: DateTime(2026, 8, 2), outfitId: 'o1')]));
      await tester.scrollUntilVisible(find.byType(WearLogHistoryCard), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('コーデから記録'), findsOneWidget);
    });

    testWidgets('削除済みIDが混じっても点数は記録時のまま', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(
                date: DateTime(2026, 8, 2),
                itemIds: const ['m1', 'gone-1', 'gone-2']),
          ]));

      await tester.scrollUntilVisible(find.byType(WearLogHistoryCard), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.widgetWithText(ClosettaChip, '3点'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('5点以上は3枚＋残数タイルで4枠に収める', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(
                date: DateTime(2026, 8, 2),
                itemIds: const ['m1', 'm2', 'm3', 'm4', 'm5']),
          ]));

      await tester.scrollUntilVisible(find.byType(WearLogHistoryCard), 200,
          scrollable: find.byType(Scrollable).first);
      // 5点 → 3枚表示 + 残り2点
      expect(find.text('+2'), findsOneWidget);
      expect(find.widgetWithText(ClosettaChip, '5点'), findsOneWidget);
    });
  });

  group('詳細シート（§21）', () {
    testWidgets('カードタップで読み取り専用シートが開く', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(date: DateTime(2026, 8, 2), memo: '長めのメモ本文', outfitId: 'o1'),
          ]));

      await _tap(tester, find.byType(WearLogHistoryCard));

      expect(find.text('2026年8月2日'), findsOneWidget);
      expect(find.text('着用アイテム'), findsOneWidget);
      expect(find.text('メモ'), findsOneWidget);
      expect(find.text('長めのメモ本文'), findsWidgets);
      expect(find.text('共有カードを作る'), findsOneWidget);
      // 編集・削除は追加しない
      expect(find.text('編集'), findsNothing);
      expect(find.text('削除'), findsNothing);
    });

    testWidgets('シートのアイテムからアイテム詳細へ遷移できる', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([_log(date: DateTime(2026, 8, 2))]));

      await _tap(tester, find.byType(WearLogHistoryCard));
      // シート内の最初のサムネイル（白ブラウス）をタップする
      await _tap(
          tester,
          find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(ClosettaItemThumbnail),
              )
              .first);

      expect(find.text('itemDetail:m1'), findsOneWidget);
    });

    testWidgets('解決できるアイテムが0件でも落ちず、共有は無効', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withLogs([
            _log(date: DateTime(2026, 8, 2), itemIds: const ['gone-1']),
          ]));

      await _tap(tester, find.byType(WearLogHistoryCard));

      expect(find.text('アイテム情報を表示できません'), findsOneWidget);
      expect(find.widgetWithText(ClosettaChip, '1点'), findsWidgets);
      final button = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '共有カードを作る'));
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('状態別UI（§9）', () {
    testWidgets('読み込み中はスケルトンで真っ白にならない', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          allItemsProvider.overrideWith((ref) async => _owned),
          wearLogsProvider
              .overrideWith((ref) => Completer<List<WearLog>>().future),
        ],
        child: MaterialApp.router(routerConfig: _router()),
      ));
      await tester.pump();

      expect(find.text('記録'), findsOneWidget);
      expect(find.byType(WearLogHistoryCard), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('記録0件の空状態から追加画面へ遷移できる', (tester) async {
      await _pump(tester, overrides: _withLogs([]));

      expect(find.text('まだ着用記録がありません'), findsOneWidget);
      expect(find.text('着たアイテムを記録すると、ここに履歴が並びます'), findsOneWidget);

      await _tap(tester, find.text('最初の記録を追加'));
      expect(find.text('wearLogForm'), findsOneWidget);
    });

    testWidgets('読み込み失敗で例外全文を出さない', (tester) async {
      await _pump(tester, overrides: [
        wearLogsProvider.overrideWith(
            (ref) async => throw Exception('PostgrestException: secret')),
      ]);

      expect(find.text('記録を読み込めませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.text('再読み込み'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });
  });

  group('レスポンシブ（§25）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester,
          overrides: _withLogs([_log(date: DateTime(2026, 8, 2))]));

      expect(tester.takeException(), isNull);
      expect(find.text('記録'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester,
          overrides: _withLogs([_log(date: DateTime(2026, 8, 2))]));

      expect(tester.takeException(), isNull);
      expect(find.byType(WearLogHistoryScreen), findsOneWidget);
    });
  });

  group('不存在の固定（§28）', () {
    testWidgets('編集・削除・カレンダー・テーマ切替がない', (tester) async {
      await _pump(tester,
          overrides: _withLogs([_log(date: DateTime(2026, 8, 2))]));

      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byIcon(Icons.calendar_month), findsNothing);
      expect(find.textContaining('円/回'), findsNothing);
    });
  });
}
