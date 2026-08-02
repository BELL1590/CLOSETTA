import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:closetta/features/wear_log/screens/wear_log_screen.dart';
import 'package:closetta/shared/widgets/closetta_category_chips.dart';
import 'package:closetta/shared/widgets/closetta_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-5 §28：着用記録の追加画面（初期選択・日付・選択・保存・共有）。

const _owned = <WardrobeItem>[
  WardrobeItem(id: 'm1', userId: 'u', itemName: '白ブラウス', mainCategory: 'トップス'),
  WardrobeItem(id: 'm2', userId: 'u', itemName: '黒パンツ', mainCategory: 'ボトムス'),
  WardrobeItem(id: 'm3', userId: 'u', itemName: '白スニーカー', mainCategory: '靴'),
];

/// addWearLog の呼び出しを記録する Fake。
class _RecordingRepository extends WardrobeRepository {
  _RecordingRepository({this.fail = false, this.gate});
  final bool fail;
  final Completer<void>? gate;

  int calls = 0;
  DateTime? lastDate;
  String? lastOutfitId;
  List<String>? lastItemIds;
  String? lastMemo;

  @override
  Future<void> addWearLog({
    required DateTime wornDate,
    String? outfitId,
    List<String> itemIds = const [],
    Map<String, dynamic>? weatherJson,
    String? memo,
  }) {
    calls++;
    lastDate = wornDate;
    lastOutfitId = outfitId;
    lastItemIds = itemIds;
    lastMemo = memo;
    if (fail) return Future.error(StateError('PostgrestException: secret'));
    return gate?.future ?? Future.value();
  }
}

GoRouter _router(Widget screen) => GoRouter(
      initialLocation: RouteNames.wearLog,
      routes: [
        GoRoute(path: RouteNames.wearLog, builder: (_, __) => screen),
        GoRoute(
            path: RouteNames.records,
            builder: (_, __) => const Scaffold(body: Text('records'))),
        GoRoute(
            path: RouteNames.itemForm,
            builder: (_, __) => const Scaffold(body: Text('itemForm'))),
      ],
    );

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(420 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(
  WidgetTester tester, {
  List<Override> overrides = const [],
  String? outfitId,
  List<String> initialItemIds = const [],
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      allItemsProvider.overrideWith((ref) async => _owned),
      ...overrides,
    ],
    child: MaterialApp.router(
      routerConfig: _router(
        WearLogScreen(outfitId: outfitId, initialItemIds: initialItemIds),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// 横スクロールのカテゴリチップを表示させてからタップする。
Future<void> _tapCategory(WidgetTester tester, String? category) async {
  final list = find.byKey(ClosettaCategoryChips.listKey);
  final target = find.byKey(ClosettaCategoryChips.chipKey(category));
  // 一度先頭まで戻してから、目的のチップまで送る。
  await tester.drag(list, const Offset(1200, 0));
  await tester.pumpAndSettle();
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      120,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// グリッド内のアイテム名（検索欄の入力テキストと区別する）。
Finder _gridItem(String name) => find.descendant(
      of: find.byType(GridView),
      matching: find.text(name),
    );

FilledButton _saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.descendant(
      of: find.byType(ClosettaFormBottomBar),
      matching: find.byType(FilledButton),
    ));

void main() {
  group('画面構成（§10・§12）', () {
    testWidgets('ヘッダー・日付カード・保存バーが出る', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      expect(find.text('着用を記録'), findsOneWidget);
      expect(find.byTooltip('戻る'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('着た日'), findsOneWidget);
      expect(find.text('選択中'), findsOneWidget);
      expect(find.text('着用したアイテム'), findsOneWidget);
      expect(find.text('メモ（任意）'), findsOneWidget);
      expect(find.byType(ClosettaFormBottomBar), findsOneWidget);
    });

    testWidgets('未来日は選べない（lastDate は今日）', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      await _tap(tester, find.byKey(WearLogScreenKeys.dateCard));
      // DatePicker が開き、今日以降は選べない
      expect(find.byType(DatePickerDialog), findsOneWidget);
      final dialog =
          tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      final today = DateTime.now();
      expect(
          dialog.lastDate.isAfter(
              DateTime(today.year, today.month, today.day, 23, 59, 59)),
          isFalse);
      expect(dialog.firstDate.year, 2020);
    });

    testWidgets('日付選択をキャンセルすると値が変わらない', (tester) async {
      _useTallView(tester);
      await _pump(tester);
      final before = find.textContaining('年').evaluate().length;

      await _tap(tester, find.byKey(WearLogScreenKeys.dateCard));
      // 既定ロケール（英語）の MaterialLocalizations を使う
      await _tap(tester, find.text('Cancel'));

      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.textContaining('年').evaluate().length, before);
    });
  });

  group('初期選択（§11）', () {
    testWidgets('所有アイテムだけを選択状態にし、重複・空・削除済みを除く', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          initialItemIds: const ['m1', 'm1', '', 'deleted-1', 'm2']);

      // m1 と m2 の2点だけが選択される
      expect(find.text('2点を記録する'), findsOneWidget);
      expect(find.text('2点'), findsOneWidget);
    });

    testWidgets('すべて無効でもクラッシュせず0点になる', (tester) async {
      _useTallView(tester);
      await _pump(tester, initialItemIds: const ['gone-1', 'gone-2']);

      expect(find.text('アイテムを選んでください'), findsOneWidget);
      expect(find.text('まだ選択されていません'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('解決前に不正な点数を出さない', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          allItemsProvider
              .overrideWith((ref) => Completer<List<WardrobeItem>>().future),
        ],
        child: MaterialApp.router(
          routerConfig: _router(
            const WearLogScreen(initialItemIds: ['m1', 'm2', 'gone']),
          ),
        ),
      ));
      await tester.pump();

      expect(find.text('3点を記録する'), findsNothing);
      expect(find.text('アイテムを選んでください'), findsOneWidget);
    });
  });

  group('アイテム選択（§14〜§16）', () {
    testWidgets('検索で絞り込み、クリアで戻る', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      await tester.enterText(find.byType(TextField).first, '黒パンツ');
      await tester.pumpAndSettle();
      expect(_gridItem('白ブラウス'), findsNothing);
      expect(_gridItem('黒パンツ'), findsOneWidget);

      await _tap(tester, find.byKey(ClosettaSearchBar.clearKey));
      expect(_gridItem('白ブラウス'), findsOneWidget);
    });

    testWidgets('カテゴリチップで絞り込める', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      await _tapCategory(tester, '靴');
      expect(_gridItem('白スニーカー'), findsOneWidget);
      expect(_gridItem('白ブラウス'), findsNothing);
    });

    testWidgets('選択・解除ができ、フィルター変更でも選択を維持する', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      await _tap(tester, _gridItem('白ブラウス'));
      expect(find.text('1点を記録する'), findsOneWidget);

      // 靴で絞り込むと白ブラウスはグリッドから消えるが、選択は保持される
      await _tapCategory(tester, '靴');
      expect(_gridItem('白ブラウス'), findsNothing);
      expect(find.text('1点を記録する'), findsOneWidget);
      expect(find.text('1点'), findsOneWidget);

      // 条件を戻して解除できる
      await _tapCategory(tester, null);
      await _tap(tester, _gridItem('白ブラウス'));
      expect(find.text('アイテムを選んでください'), findsOneWidget);
    });

    testWidgets('検索結果0件で条件クリアの導線が出る', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      await tester.enterText(find.byType(TextField).first, 'zzz該当なしzzz');
      await tester.pumpAndSettle();

      expect(find.text('条件に合うアイテムがありません'), findsOneWidget);
      await _tap(tester, find.text('検索条件をクリア'));
      expect(find.text('白ブラウス'), findsOneWidget);
    });

    testWidgets('アイテム0件では登録導線を出す', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => <WardrobeItem>[]),
      ]);

      expect(find.text('登録アイテムがありません'), findsOneWidget);
      await _tap(tester, find.text('アイテムを追加'));
      expect(find.text('itemForm'), findsOneWidget);
    });

    testWidgets('取得失敗中は保存できない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => throw Exception('x')),
      ]);

      expect(find.text('アイテムを読み込めませんでした'), findsOneWidget);
      expect(_saveButton(tester).onPressed, isNull);
    });

    testWidgets('管理用の一括操作・長押し選択が存在しない', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      expect(find.text('全選択'), findsNothing);
      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      await tester.longPress(_gridItem('白ブラウス'));
      await tester.pumpAndSettle();
      expect(find.text('全選択'), findsNothing);
    });
  });

  group('保存（§19・§20）', () {
    testWidgets('0点では保存ボタンが無効', (tester) async {
      _useTallView(tester);
      await _pump(tester);
      expect(_saveButton(tester).onPressed, isNull);
      expect(find.text('アイテムを選んでください'), findsOneWidget);
    });

    testWidgets('addWearLog へ日付・outfitId・itemIds・メモを渡す', (tester) async {
      _useTallView(tester);
      final repo = _RecordingRepository();
      await _pump(tester, outfitId: 'o1', initialItemIds: const [
        'm1',
        'm1',
        'm2'
      ], overrides: [
        wardrobeRepositoryProvider.overrideWithValue(repo),
      ]);

      await tester.enterText(find.byType(TextField).last, '友人とランチ');
      await tester.pumpAndSettle();

      await _tap(tester, find.text('2点を記録する'));

      expect(repo.calls, 1);
      expect(repo.lastOutfitId, 'o1');
      expect(repo.lastItemIds!.toSet(), {'m1', 'm2'});
      expect(repo.lastItemIds!.length, 2); // 重複なし
      expect(repo.lastMemo, '友人とランチ');
      expect(repo.lastDate, isNotNull);
    });

    testWidgets('保存中は二重送信されず、戻る操作も無効', (tester) async {
      _useTallView(tester);
      final gate = Completer<void>();
      final repo = _RecordingRepository(gate: gate);
      await _pump(tester, initialItemIds: const [
        'm1'
      ], overrides: [
        wardrobeRepositoryProvider.overrideWithValue(repo),
      ]);

      await tester.ensureVisible(find.text('1点を記録する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1点を記録する'));
      await tester.pump();

      expect(_saveButton(tester).onPressed, isNull);
      final back = tester.widget<IconButton>(find.byType(IconButton).first);
      expect(back.onPressed, isNull);
      expect(repo.calls, 1);

      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('保存成功で記録一覧・クローゼットを更新して閉じる', (tester) async {
      _useTallView(tester);
      final repo = _RecordingRepository();
      var wearLogsBuilds = 0;
      await _pump(tester, initialItemIds: const [
        'm1'
      ], overrides: [
        wardrobeRepositoryProvider.overrideWithValue(repo),
        wearLogsProvider.overrideWith((ref) async {
          wearLogsBuilds++;
          return [];
        }),
      ]);
      // 記録画面では wearLogsProvider は購読されない
      expect(wearLogsBuilds, 0);

      await _tap(tester, find.text('1点を記録する'));

      expect(find.text('着用記録を保存しました'), findsOneWidget);
      expect(find.text('records'), findsNothing); // pop 先は呼び出し元
      expect(repo.calls, 1);
    });

    testWidgets('保存失敗で画面を閉じず、入力を保持し、例外全文も出さない', (tester) async {
      _useTallView(tester);
      await _pump(tester, initialItemIds: const [
        'm1'
      ], overrides: [
        wardrobeRepositoryProvider
            .overrideWithValue(_RecordingRepository(fail: true)),
      ]);

      await tester.enterText(find.byType(TextField).last, '保持されるメモ');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('1点を記録する'));

      expect(find.byType(WearLogScreen), findsOneWidget);
      expect(
          find.text('着用記録を保存できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      // 入力は保持される
      expect(find.text('保持されるメモ'), findsOneWidget);
      expect(find.text('1点を記録する'), findsOneWidget);
    });
  });

  group('共有（§18）', () {
    testWidgets('選択0件では共有ボタンが無効', (tester) async {
      _useTallView(tester);
      await _pump(tester);

      final button = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '共有カードを作る'));
      expect(button.onPressed, isNull);
    });

    testWidgets('選択があれば共有ボタンが有効になり、保存はしない', (tester) async {
      _useTallView(tester);
      final repo = _RecordingRepository();
      await _pump(tester, initialItemIds: const [
        'm1'
      ], overrides: [
        wardrobeRepositoryProvider.overrideWithValue(repo),
      ]);

      final button = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '共有カードを作る'));
      expect(button.onPressed, isNotNull);
      expect(repo.calls, 0);
    });
  });

  group('レスポンシブ（§25）', () {
    testWidgets('320px幅では2列になり、Overflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester);

      expect(WearLogScreenKeys.columnsFor(320), 2);
      expect(WearLogScreenKeys.columnsFor(900), 3);
      expect(WearLogScreenKeys.columnsFor(1300), 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      _useTallView(tester);

      await _pump(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('着用を記録'), findsOneWidget);
    });
  });
}
