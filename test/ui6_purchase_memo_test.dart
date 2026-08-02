import 'dart:async';

import 'package:closetta/core/constants/plan_constants.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/data/repositories/purchase_memo_repository.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:closetta/features/purchase_memo/purchase_memo_filter_logic.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_form_screen.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_checklist.dart';
import 'package:closetta/shared/widgets/closetta_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-6 §35：購入予定メモ一覧・追加/編集。

PurchaseMemo _memo({
  String id = 'pm1',
  String? name = '黒のローファー',
  String status = 'considering',
  String? category = '靴',
  String? subCategory = 'ローファー',
  String? priority = 'mid',
  int? price = 12000,
  Map<String, bool> check = const {},
}) =>
    PurchaseMemo(
      id: id,
      userId: 'u1',
      itemName: name,
      category: category,
      subCategory: subCategory,
      expectedPrice: price,
      priority: priority,
      status: status,
      prePurchaseCheck: check,
    );

/// 更新・削除の呼び出しを記録する Fake。
class _RecordingRepository extends PurchaseMemoRepository {
  _RecordingRepository({this.failDelete = false});
  final bool failDelete;
  int statusCalls = 0;
  int deleteCalls = 0;
  String? lastStatus;

  @override
  Future<void> updateStatus(String id, String status) {
    statusCalls++;
    lastStatus = status;
    return Future.value();
  }

  @override
  Future<void> deleteMemo(String id) {
    deleteCalls++;
    if (failDelete) {
      return Future.error(StateError('PostgrestException: secret'));
    }
    return Future.value();
  }
}

/// 保存を失敗させる Fake。
class _FailingRepository extends PurchaseMemoRepository {
  @override
  Future<String> createMemo(PurchaseMemo memo) =>
      Future.error(StateError('PostgrestException: secret'));
}

GoRouter _router({Widget? home}) => GoRouter(
      initialLocation: RouteNames.purchaseMemo,
      routes: [
        GoRoute(
            path: RouteNames.purchaseMemo,
            builder: (_, __) => home ?? const PurchaseMemoScreen()),
        GoRoute(
            path: RouteNames.purchaseMemoForm,
            builder: (_, state) {
              final extra = state.extra;
              final memo =
                  (extra is Map) ? extra['memo'] as PurchaseMemo? : null;
              return PurchaseMemoFormScreen(memo: memo);
            }),
        GoRoute(
            path: RouteNames.paywall,
            builder: (_, state) =>
                Scaffold(body: Text('paywall:${state.extra}'))),
      ],
    );

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(420 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const [], Widget? home}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      routerConfig: _router(home: home),
      locale: const Locale('ja', 'JP'),
      supportedLocales: const [Locale('ja', 'JP')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  ));
  await tester.pumpAndSettle();
}

List<Override> _withMemos(List<PurchaseMemo> memos) =>
    [purchaseMemosProvider.overrideWith((ref) async => memos)];

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  group('一覧の基本表示（§5〜§10）', () {
    testWidgets('ヘッダー・追加CTA・検索・ステータスチップが出る', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      expect(find.text('購入予定メモ'), findsOneWidget);
      expect(find.text('気になるアイテムを、買う前に整理'), findsOneWidget);
      expect(find.byTooltip('戻る'), findsOneWidget);
      expect(find.text('気になるものをメモ'), findsOneWidget);
      expect(find.text('メモを追加'), findsOneWidget);
      expect(find.byType(ClosettaSearchBar), findsOneWidget);
      expect(find.byKey(PurchaseMemoScreenKeys.statusChips), findsOneWidget);
      expect(find.byKey(PurchaseMemoScreenKeys.filterButton), findsOneWidget);
      expect(find.byKey(PurchaseMemoScreenKeys.sortButton), findsOneWidget);
      // AppBar・FAB は使わない
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('件数表示がフィルターの有無で切り替わる', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withMemos([_memo(), _memo(id: 'pm2', name: '白シャツ')]));

      expect(find.text('2件'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '白シャツ');
      await tester.pumpAndSettle();
      expect(find.text('2件中 1件を表示'), findsOneWidget);
    });
  });

  group('複数選択の廃止（§4）', () {
    testWidgets('選択・全選択・一括削除の導線が存在しない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      expect(find.text('選択'), findsNothing);
      expect(find.text('全選択'), findsNothing);
      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.textContaining('削除（'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('長押ししても選択モードに入らない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      await tester.longPress(find.text('黒のローファー'));
      await tester.pumpAndSettle();

      expect(find.textContaining('件選択中'), findsNothing);
      expect(find.text('全選択'), findsNothing);
    });
  });

  group('検索・フィルター（§7〜§9）', () {
    testWidgets('ステータスチップで絞り込む（他条件は消さない）', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withMemos([
            _memo(),
            _memo(id: 'pm2', name: '白シャツ', status: 'purchased'),
          ]));

      await tester.enterText(find.byType(TextField).first, 'シャツ');
      await tester.pumpAndSettle();
      await _tap(
          tester, find.byKey(PurchaseMemoScreenKeys.statusChip('purchased')));

      expect(find.text('白シャツ'), findsOneWidget);
      expect(find.text('黒のローファー'), findsNothing);
      // 検索条件は保持されている
      expect(find.text('2件中 1件を表示'), findsOneWidget);
    });

    testWidgets('絞り込みシートで優先度を適用し、クリアできる', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withMemos([
            _memo(priority: 'high'),
            _memo(id: 'pm2', name: '白シャツ', priority: 'low'),
          ]));

      await _tap(tester, find.byKey(PurchaseMemoScreenKeys.filterButton));
      await _tap(tester, find.widgetWithText(ClosettaOptionChip, '高'));
      await _tap(tester, find.byKey(const Key('purchaseMemoFilterApply')));

      expect(find.text('黒のローファー'), findsOneWidget);
      expect(find.text('白シャツ'), findsNothing);

      await _tap(tester, find.byKey(PurchaseMemoScreenKeys.filterButton));
      await _tap(tester, find.byKey(const Key('purchaseMemoFilterClear')));
      expect(find.text('白シャツ'), findsOneWidget);
    });

    testWidgets('並び替えシートで名前順に変更できる', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      await _tap(tester, find.byKey(PurchaseMemoScreenKeys.sortButton));
      await _tap(tester, find.byKey(const Key('purchaseMemoSortOption:name')));

      expect(find.text('名前順'), findsOneWidget);
    });

    testWidgets('検索結果0件で条件クリアの導線が出る', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      await tester.enterText(find.byType(TextField).first, 'zzz該当なしzzz');
      await tester.pumpAndSettle();

      expect(find.text('条件に合うメモがありません'), findsOneWidget);
      await _tap(tester, find.text('条件をクリア'));
      expect(find.text('黒のローファー'), findsOneWidget);
    });
  });

  group('カード操作（§11・§23）', () {
    testWidgets('カードに名前・価格・ステータス・チェック進捗が出る', (tester) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: _withMemos([
            _memo(check: const {'not_duplicate': true, 'has_scene': true}),
          ]));

      expect(find.text('黒のローファー'), findsOneWidget);
      expect(find.textContaining('12,000'), findsOneWidget);
      expect(find.text('検討中'), findsWidgets);
      expect(find.text('チェック 2/5'), findsOneWidget);
    });

    testWidgets('カードタップで編集画面へ遷移する', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      await _tap(tester, find.text('黒のローファー'));
      expect(find.text('購入予定メモを編集'), findsOneWidget);
    });

    testWidgets('同じステータスへは更新しない', (tester) async {
      _useTallView(tester);
      final repo = _RecordingRepository();
      await _pump(tester, overrides: [
        ..._withMemos([_memo(status: 'considering')]),
        purchaseMemoRepositoryProvider.overrideWithValue(repo),
      ]);

      await _tap(tester, find.byKey(PurchaseMemoCard.menuKey));
      // 現在のステータスは選択不可
      final current = tester.widget<PopupMenuItem<String>>(
          find.widgetWithText(PopupMenuItem<String>, '「検討中」に変更'));
      expect(current.enabled, isFalse);

      await _tap(tester, find.text('「購入済み」に変更'));
      expect(repo.statusCalls, 1);
      expect(repo.lastStatus, 'purchased');
    });

    testWidgets('削除は確認ダイアログを出し、キャンセルでは実行しない', (tester) async {
      _useTallView(tester);
      final repo = _RecordingRepository();
      await _pump(tester, overrides: [
        ..._withMemos([_memo()]),
        purchaseMemoRepositoryProvider.overrideWithValue(repo),
      ]);

      await _tap(tester, find.byKey(PurchaseMemoCard.menuKey));
      await _tap(tester, find.text('削除'));

      expect(find.text('この購入予定メモを削除しますか？'), findsOneWidget);
      expect(find.text('画像も削除されます。この操作は元に戻せません。'), findsOneWidget);

      await _tap(tester, find.text('キャンセル'));
      expect(repo.deleteCalls, 0);
      expect(find.text('黒のローファー'), findsOneWidget);
    });

    testWidgets('削除失敗でカードを消さず、例外全文も出さない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        ..._withMemos([_memo()]),
        purchaseMemoRepositoryProvider
            .overrideWithValue(_RecordingRepository(failDelete: true)),
      ]);

      await _tap(tester, find.byKey(PurchaseMemoCard.menuKey));
      await _tap(tester, find.text('削除'));
      await _tap(tester, find.text('削除する'));

      expect(find.text('黒のローファー'), findsOneWidget);
      expect(find.text('削除できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });
  });

  group('一覧の状態別UI（§12）', () {
    testWidgets('読み込み中はスケルトンで真っ白にならない', (tester) async {
      _useTallView(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          purchaseMemosProvider
              .overrideWith((ref) => Completer<List<PurchaseMemo>>().future),
        ],
        child: MaterialApp.router(routerConfig: _router()),
      ));
      await tester.pump();

      expect(find.text('購入予定メモ'), findsOneWidget);
      expect(find.byType(PurchaseMemoCard), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('0件の空状態から追加できる', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        ..._withMemos([]),
        usageSummaryProvider.overrideWith((ref) async => const UsageSummary(
              itemCount: 0,
              imageCount: 0,
              storageBytes: 0,
              maxItems: 30,
              maxStorageBytes: 1000,
              isPremium: false,
              plan: 'free',
              purchaseMemoCount: 0,
              maxPurchaseMemos: 20,
            )),
      ]);

      expect(find.text('まだ購入予定メモがありません'), findsOneWidget);
      expect(find.text('気になるアイテムを残して、買う前に整理してみましょう'), findsOneWidget);

      await _tap(tester, find.text('最初のメモを追加'));
      expect(find.text('購入予定メモを追加'), findsOneWidget);
    });

    testWidgets('読み込み失敗で例外全文を出さない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        purchaseMemosProvider.overrideWith(
            (ref) async => throw Exception('PostgrestException: secret')),
      ]);

      expect(find.text('購入予定メモを読み込めませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.text('再読み込み'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });

    testWidgets('上限到達では Paywall へ遷移する', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: [
        ..._withMemos([_memo()]),
        usageSummaryProvider.overrideWith((ref) async => const UsageSummary(
              itemCount: 0,
              imageCount: 0,
              storageBytes: 0,
              maxItems: 30,
              maxStorageBytes: 1000,
              isPremium: false,
              plan: 'free',
              purchaseMemoCount: 20,
              maxPurchaseMemos: 20,
            )),
      ]);

      await _tap(tester, find.text('メモを追加'));
      expect(find.textContaining('paywall:'), findsOneWidget);
    });
  });

  group('フォーム（§13〜§22）', () {
    Future<void> pumpForm(WidgetTester tester,
        {PurchaseMemo? memo, List<Override> overrides = const []}) async {
      _useTallView(tester);
      await _pump(tester,
          overrides: overrides, home: PurchaseMemoFormScreen(memo: memo));
    }

    testWidgets('新規・編集でタイトルが変わり、既存値が入る', (tester) async {
      await pumpForm(tester);
      expect(find.text('購入予定メモを追加'), findsOneWidget);
      expect(find.text('メモを保存'), findsOneWidget);

      await pumpForm(tester, memo: _memo());
      expect(find.text('購入予定メモを編集'), findsOneWidget);
      expect(find.text('変更を保存'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('基本情報'), 150,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('黒のローファー'), findsWidgets);
    });

    testWidgets('アイテム名が空欄では保存ボタンが無効', (tester) async {
      await pumpForm(tester);

      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);

      await tester.enterText(find.byType(TextField).first, 'テスト');
      await tester.pumpAndSettle();
      final after = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(after.onPressed, isNotNull);
    });

    testWidgets('写真なしプレースホルダーと選択ボタンが出る', (tester) async {
      await pumpForm(tester);

      expect(find.text('商品の写真を追加'), findsOneWidget);
      expect(find.text('あとで見返しやすくなります'), findsOneWidget);
      expect(find.text('写真を選ぶ'), findsOneWidget);
    });

    testWidgets('カテゴリ変更でサブカテゴリがリセットされる', (tester) async {
      await pumpForm(tester, memo: _memo());

      await tester.scrollUntilVisible(
          find.widgetWithText(ClosettaOptionChip, 'ローファー'), 150,
          scrollable: find.byType(Scrollable).first);
      final before = tester.widget<ClosettaOptionChip>(
          find.widgetWithText(ClosettaOptionChip, 'ローファー'));
      expect(before.selected, isTrue);

      await _tap(tester, find.widgetWithText(ClosettaOptionChip, 'トップス'));
      // 靴のサブカテゴリは消え、未設定が選ばれる
      expect(find.widgetWithText(ClosettaOptionChip, 'ローファー'), findsNothing);
    });

    testWidgets('買う前チェックを操作でき、判定が更新される', (tester) async {
      await pumpForm(tester);

      await tester.scrollUntilVisible(find.text('買う前チェック'), 150,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('0 / 5'), findsOneWidget);

      final first = PrePurchaseCheck.items.first.$1;
      await _tap(tester, find.byKey(PurchaseMemoChecklist.itemKey(first)));
      expect(find.text('1 / 5'), findsOneWidget);
    });

    testWidgets('保存失敗で入力を保持し、例外全文を出さない', (tester) async {
      await pumpForm(tester, overrides: [
        purchaseMemoRepositoryProvider.overrideWithValue(_FailingRepository()),
      ]);

      await tester.enterText(find.byType(TextField).first, 'テストメモ');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('メモを保存'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(PurchaseMemoFormScreen), findsOneWidget);
      expect(find.text('購入予定メモを保存できませんでした。通信状態を確認して、もう一度お試しください。'),
          findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.text('テストメモ'), findsOneWidget);
    });

    testWidgets('不正な商品URLでもクラッシュしない', (tester) async {
      await pumpForm(tester);

      await tester.scrollUntilVisible(find.text('メモ・リンク'), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.byType(TextField).last, 'not a url ::::');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('レスポンシブ・不存在の固定（§32・§35）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester, overrides: _withMemos([_memo()]));

      expect(tester.takeException(), isNull);
      expect(find.text('購入予定メモ'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      _useTallView(tester);

      await _pump(tester, overrides: _withMemos([_memo()]));

      expect(tester.takeException(), isNull);
      expect(find.byType(PurchaseMemoScreen), findsOneWidget);
    });

    testWidgets('テーマ切替UI・WebView・EC導線がない', (tester) async {
      _useTallView(tester);
      await _pump(tester, overrides: _withMemos([_memo()]));

      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
      expect(find.textContaining('Amazon'), findsNothing);
      expect(find.textContaining('楽天'), findsNothing);
      expect(find.textContaining('円/回'), findsNothing);
    });
  });

  group('フィルターロジックの互換', () {
    test('並び替えの選択肢は既存定義のまま', () {
      expect(PurchaseMemoSort.values.first, PurchaseMemoSort.newest);
      expect(PurchaseMemoSort.values.map((e) => e.label), contains('名前順'));
    });

    test('ステータス定義は新設・改名していない', () {
      expect(PurchaseMemoStatus.labels.keys.toList(),
          ['considering', 'hold', 'planned', 'purchased', 'skipped']);
    });
  });
}
