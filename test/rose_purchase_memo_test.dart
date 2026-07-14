import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_form_screen.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-7C：CLOSETTA Rose 専用購入メモ一覧・フォーム。
/// 一覧ロジック・保存・削除・上限判定は既存を共有し、UI状態を検証する。
void main() {
  late PurchaseMemo? originalPm1;

  setUp(() {
    originalPm1 = MockData.instance.memoById('pm1');
  });
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard', plan: 'free');
    // pm1 をテスト前の状態へ戻す（ステータス変更等の復元）
    final pm1 = originalPm1;
    if (pm1 != null && MockData.instance.memoById('pm1') != null) {
      MockData.instance.replaceMemo('pm1', pm1);
    }
  });

  void useRose({String plan = 'free'}) {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'closettaRose', plan: plan);
  }

  UsageSummary summary({
    int memoCount = 1,
    int maxMemos = 20,
    bool isPremium = false,
  }) =>
      UsageSummary(
        itemCount: 0,
        imageCount: 0,
        storageBytes: 0,
        maxItems: 30,
        maxStorageBytes: 1000,
        isPremium: isPremium,
        plan: isPremium ? 'premium' : 'free',
        purchaseMemoCount: memoCount,
        maxPurchaseMemos: maxMemos,
      );

  Future<void> pumpList(WidgetTester tester,
      {List<Override> overrides = const [],
      Size size = const Size(390, 2400),
      double textScale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const PurchaseMemoScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('スキン分岐（一覧）', () {
    testWidgets('closettaRose なら Rose 一覧（件数サマリー・Rose FAB）',
        (tester) async {
      useRose();
      await pumpList(tester);
      expect(find.text('購入メモ'), findsOneWidget);
      expect(find.text('購入候補'), findsOneWidget);
      expect(find.text('購入メモを追加'), findsOneWidget);
      // 既存 standard の見出しは出ない
      expect(find.text('購入予定メモ'), findsNothing);
      expect(find.text('メモを追加'), findsNothing);
    });

    testWidgets('standard では既存一覧のまま', (tester) async {
      await pumpList(tester);
      expect(find.text('購入予定メモ'), findsOneWidget);
      expect(find.text('メモを追加'), findsOneWidget);
      expect(find.text('購入候補'), findsNothing);
    });
  });

  group('件数サマリー・上限', () {
    testWidgets('Free は count / 20 件 を表示', (tester) async {
      useRose();
      await pumpList(tester);
      expect(find.text('1 / 20 件'), findsOneWidget);
      expect(find.textContaining('無制限'), findsNothing);
    });

    testWidgets('Free 残り3件以下で控えめな残数案内', (tester) async {
      useRose();
      await pumpList(tester, overrides: [
        usageSummaryProvider
            .overrideWith((ref) async => summary(memoCount: 18)),
      ]);
      expect(find.text('あと2件登録できます'), findsOneWidget);
    });

    testWidgets('Free 上限到達で案内（価格・無制限なし）', (tester) async {
      useRose();
      await pumpList(tester, overrides: [
        usageSummaryProvider
            .overrideWith((ref) async => summary(memoCount: 20)),
      ]);
      expect(find.text('20 / 20 件'), findsOneWidget);
      expect(find.text('登録上限に達しました'), findsOneWidget);
      expect(find.text('Premiumなら200件まで保存できます'), findsOneWidget);
      // プランの固定価格は出さない（メモ自体の価格表示は除く）
      expect(find.text('¥480'), findsNothing);
      expect(find.text('¥3,800'), findsNothing);
      expect(find.textContaining('無制限'), findsNothing);
    });

    testWidgets('Premium 上限到達は Premium 案内を出さない', (tester) async {
      useRose(plan: 'premium');
      await pumpList(tester, overrides: [
        usageSummaryProvider.overrideWith((ref) async =>
            summary(memoCount: 200, maxMemos: 200, isPremium: true)),
      ]);
      expect(find.text('200 / 200 件'), findsOneWidget);
      expect(find.text('登録上限に達しました'), findsOneWidget);
      expect(find.text('Premiumなら200件まで保存できます'), findsNothing);
    });

    testWidgets('上限到達時の FAB は既存 Paywall へ（Rose）', (tester) async {
      useRose();
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => const PurchaseMemoScreen()),
        GoRoute(
            path: '/paywall',
            builder: (_, state) => Scaffold(
                body: Text('PAYWALL_DEST ${state.extra ?? ''}'))),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          usageSummaryProvider
              .overrideWith((ref) async => summary(memoCount: 20)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('購入メモを追加'));
      await tester.pumpAndSettle();
      expect(find.textContaining('PAYWALL_DEST'), findsOneWidget);
    });
  });

  group('カード・ステータス', () {
    testWidgets('カードに商品名・価格・ブランド・ステータスを表示', (tester) async {
      useRose();
      await pumpList(tester);
      expect(find.text('白スニーカー（追加検討）'), findsOneWidget);
      expect(find.textContaining('8,900'), findsOneWidget);
      expect(find.textContaining('デモブランド'), findsOneWidget);
      expect(find.text('検討中'), findsWidgets); // カードの状態バッジ＋フィルタチップ
    });

    testWidgets('クイック操作で購入済みに変更できる（既存処理共有）',
        (tester) async {
      useRose();
      await pumpList(tester);
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('「購入済み」に変更'));
      await tester.pumpAndSettle();
      expect(MockData.instance.memoById('pm1')?.status, 'purchased');
    });

    testWidgets('ステータスチップで絞り込み・0件時は条件クリア', (tester) async {
      useRose();
      await pumpList(tester);
      // mock は considering のみ → 購入済みで絞ると0件
      await tester.ensureVisible(find.text('購入済み'));
      await tester.tap(find.text('購入済み'));
      await tester.pumpAndSettle();
      expect(find.text('条件に合う購入メモがありません'), findsOneWidget);

      await tester.tap(find.text('条件をクリア').last);
      await tester.pumpAndSettle();
      expect(find.text('白スニーカー（追加検討）'), findsOneWidget);
    });

    testWidgets('登録0件は専用の空状態とCTA', (tester) async {
      useRose();
      await pumpList(tester, overrides: [
        purchaseMemosProvider
            .overrideWith((ref) async => const <PurchaseMemo>[]),
      ]);
      expect(find.text('購入メモはまだありません'), findsOneWidget);
      expect(find.text('気になる服をメモして、買い物を整理しましょう'), findsOneWidget);
      expect(find.text('最初の購入メモを追加'), findsOneWidget);
    });
  });

  group('Rose フォーム', () {
    Future<void> pumpForm(WidgetTester tester, {PurchaseMemo? memo}) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(home: PurchaseMemoFormScreen(memo: memo)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('closettaRose なら Rose フォーム', (tester) async {
      useRose();
      await pumpForm(tester);
      expect(find.text('購入メモを追加'), findsOneWidget);
      expect(find.text('商品の写真を追加'), findsOneWidget);
      expect(find.text('購入メモを登録'), findsOneWidget);
      expect(find.text('保存する'), findsNothing);
    });

    testWidgets('standard では既存フォームのまま', (tester) async {
      await pumpForm(tester);
      expect(find.text('保存する'), findsOneWidget);
      expect(find.text('商品の写真を追加'), findsNothing);
    });

    testWidgets('必須（アイテム名）未入力では登録CTAが disabled', (tester) async {
      useRose();
      await pumpForm(tester);
      ElevatedButton cta() => tester.widget<ElevatedButton>(find.ancestor(
            of: find.text('購入メモを登録'),
            matching: find.byType(ElevatedButton),
          ));
      expect(cta().onPressed, isNull);

      await tester.enterText(find.byType(TextField).first, '黒のローファー');
      await tester.pump();
      expect(cta().onPressed, isNotNull);
    });

    testWidgets('ステータス選択（既存値・新規は検討中が既定）', (tester) async {
      useRose();
      await pumpForm(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();

      final chip = tester.widget<ChoiceChip>(find.ancestor(
        of: find.text('検討中'),
        matching: find.byType(ChoiceChip),
      ));
      expect(chip.selected, isTrue); // 既定値 considering
      expect(find.text('購入済み'), findsOneWidget);
      expect(find.text('見送り'), findsOneWidget);
    });

    testWidgets('編集は既存値復元・変更を保存・削除導線あり', (tester) async {
      useRose();
      final memo = MockData.instance.memoById('pm1')!;
      await pumpForm(tester, memo: memo);
      expect(find.text('購入メモを編集'), findsOneWidget);
      expect(find.text('変更を保存'), findsOneWidget);
      expect(find.text('白スニーカー（追加検討）'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      expect(find.text('この購入メモを削除'), findsOneWidget);
    });

    testWidgets('新規フォームには削除導線を出さない', (tester) async {
      useRose();
      await pumpForm(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      expect(find.text('この購入メモを削除'), findsNothing);
    });

    testWidgets('フォーム内削除：確認 → 実行で削除・一覧へ戻る', (tester) async {
      useRose();
      // テスト用メモを追加（pm1 は温存）
      final id = MockData.instance.addMemo(const PurchaseMemo(
        id: 'tmp',
        userId: 'mock-user',
        itemName: '削除テスト用メモ',
        status: 'considering',
      ));
      addTearDown(() => MockData.instance.removeMemo(id));
      final memo = MockData.instance.memoById(id)!;

      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // '/form' を '/' の子ルートにして pop で戻れるスタックを作る
      final router = GoRouter(initialLocation: '/form', routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('LIST_DEST')),
          routes: [
            GoRoute(
                path: 'form',
                builder: (_, __) => PurchaseMemoFormScreen(memo: memo)),
          ],
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('この購入メモを削除'));
      await tester.pumpAndSettle();
      expect(find.text('この購入メモを削除しますか？'), findsOneWidget);

      // キャンセルでは削除されない
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(MockData.instance.memoById(id), isNotNull);

      await tester.tap(find.text('この購入メモを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(MockData.instance.memoById(id), isNull);
      expect(find.text('LIST_DEST'), findsOneWidget);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3・長い商品名でも overflow しない',
        (tester) async {
      useRose();
      final id = MockData.instance.addMemo(PurchaseMemo(
        id: 'tmp',
        userId: 'mock-user',
        itemName: 'とても長い商品名のオーバーフロー確認用アイテムです（秋冬向け・限定カラー）',
        brand: 'とても長いブランド名オーバーフローチェック',
        expectedPrice: 1234567,
        memo: '長いメモテキスト。' * 10,
        status: 'planned',
      ));
      addTearDown(() => MockData.instance.removeMemo(id));

      await pumpList(tester,
          size: const Size(320, 2600), textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });
}
