import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/item_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-7D：CLOSETTA Rose 専用アイテム詳細。
/// item 取得・着用記録・共有・削除は既存処理を共有し、UI状態を検証する。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  const worn = WardrobeItem(
    id: 'd-worn',
    userId: 'mock-user',
    itemName: 'ローズコート',
    mainCategory: 'アウター',
    subCategory: 'コート',
    color: 'ベージュ',
    brand: 'デモブランド',
    purchasePrice: 12000,
    season: ['秋', '冬'],
    scene: ['通勤'],
    wearCount: 4,
    memo: 'お気に入りの一着',
  );

  const unworn = WardrobeItem(
    id: 'd-unworn',
    userId: 'mock-user',
    itemName: '未着用ニット',
    mainCategory: 'トップス',
    wearCount: 0,
  );

  /// itemDetailProvider を上書きして任意の item/null/error を注入する。
  /// 詳細は '/'（クローゼット相当）配下に置き、削除後の pop 先を用意する。
  Future<void> pumpDetail(
    WidgetTester tester, {
    required String id,
    WardrobeItem? item,
    bool error = false,
    List<GoRoute> extraRoutes = const [],
    Size size = const Size(390, 2600),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('CLOSET_DEST')),
          routes: [
            GoRoute(
                path: 'detail',
                builder: (_, __) => ItemDetailScreen(itemId: id)),
          ],
        ),
        GoRoute(
            path: RouteNames.wearLog,
            builder: (_, __) => const Scaffold(body: Text('WEARLOG_DEST'))),
        GoRoute(
            path: RouteNames.itemForm,
            builder: (_, __) => const Scaffold(body: Text('ITEMFORM_DEST'))),
        ...extraRoutes,
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        itemDetailProvider(id).overrideWith((ref) async {
          if (error) throw Exception('boom');
          return item;
        }),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose 詳細（クイックアクション）', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-worn', item: worn);
      expect(find.text('アイテム詳細'), findsOneWidget);
      expect(find.text('今日着た'), findsOneWidget);
      expect(find.text('着用サマリー'), findsOneWidget);
      // 既存 standard のボタン文言は出ない
      expect(find.text('共有カードを作る'), findsNothing);
    });

    testWidgets('standard では既存詳細のまま', (tester) async {
      await pumpDetail(tester, id: 'd-worn', item: worn);
      expect(find.text('共有カードを作る'), findsOneWidget);
      expect(find.text('今日着た'), findsNothing);
      expect(find.text('着用サマリー'), findsNothing);
    });
  });

  group('基本表示', () {
    testWidgets('名前・ブランド・カテゴリ・色・季節・購入金額・メモ', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-worn', item: worn);
      expect(find.text('ローズコート'), findsOneWidget);
      expect(find.text('デモブランド'), findsOneWidget);
      expect(find.text('アウター / コート'), findsOneWidget);
      expect(find.text('ベージュ'), findsOneWidget);
      expect(find.text('秋'), findsOneWidget); // タグChip
      expect(find.textContaining('12,000'), findsOneWidget);
      expect(find.text('お気に入りの一着'), findsOneWidget);
    });

    testWidgets('メモ空はメモセクション非表示・null安全', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-unworn', item: unworn);
      expect(find.text('メモ'), findsNothing);
      expect(find.text('購入情報'), findsNothing); // 購入情報なし
      expect(tester.takeException(), isNull);
    });
  });

  group('着用サマリー', () {
    testWidgets('着用ありは回数・最終着用を表示（着用単価は非表示・v1）',
        (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-worn', item: worn);
      expect(find.text('4回'), findsOneWidget);
      expect(find.text('着用回数'), findsOneWidget);
      expect(find.text('最終着用'), findsOneWidget);
      // v1では着用単価（1回コスト）を表示しない
      expect(find.text('1回コスト'), findsNothing);
      expect(find.text('着用単価'), findsNothing);
    });

    testWidgets('purchasePrice と wearCount があっても着用単価を出さない',
        (tester) async {
      useRose();
      // 12000円 / 4回 = 300円 の着用単価が計算可能でも表示しない
      await pumpDetail(tester, id: 'd-worn', item: worn);
      expect(find.text('1回コスト'), findsNothing);
      expect(find.textContaining('300'), findsNothing);
    });

    testWidgets('未着用は案内＋記録CTA', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-unworn', item: unworn);
      expect(find.text('まだ着用記録がありません'), findsOneWidget);
      expect(find.text('今日着たことを記録'), findsOneWidget);
    });

    testWidgets('今日着たで既存の着用記録フローへ（アイテム事前選択）',
        (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-worn', item: worn);
      await tester.tap(find.text('今日着た'));
      await tester.pumpAndSettle();
      expect(find.text('WEARLOG_DEST'), findsOneWidget);
    });
  });

  group('編集・共有・削除', () {
    testWidgets('編集で既存 itemForm へ遷移', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'd-worn', item: worn);
      await tester.tap(find.text('編集'));
      await tester.pumpAndSettle();
      expect(find.text('ITEMFORM_DEST'), findsOneWidget);
    });

    testWidgets('アイテム削除：確認→キャンセルで維持・実行で削除処理', (tester) async {
      useRose();
      // mock の実アイテム m1 を使い、削除処理（mock removeItem）まで通す
      final item = MockData.instance.itemById('m1')!;
      final before = MockData.instance.items.length;
      await pumpDetail(tester, id: 'm1', item: item, extraRoutes: [
        GoRoute(
            path: '/back',
            builder: (_, __) => const Scaffold(body: Text('BACK'))),
      ]);

      await tester.tap(find.text('このアイテムを削除'));
      await tester.pumpAndSettle();
      expect(find.text('このアイテムを削除しますか？'), findsOneWidget);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(MockData.instance.items.length, before);

      await tester.tap(find.text('このアイテムを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(MockData.instance.itemById('m1'), isNull);
    });
  });

  group('エラー・存在しないID', () {
    testWidgets('存在しないID（null）はクローゼットへ戻る導線', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'missing', item: null);
      expect(find.text('アイテムが見つかりません'), findsOneWidget);
      expect(find.text('クローゼットへ戻る'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Provider error はエラー文言でクラッシュしない', (tester) async {
      useRose();
      await pumpDetail(tester, id: 'err', error: true);
      expect(find.text('アイテム情報を読み込めませんでした'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3・長い名前/メモ/多数タグでも overflow なし',
        (tester) async {
      useRose();
      const many = WardrobeItem(
        id: 'd-long',
        userId: 'mock-user',
        itemName: 'とても長いアイテム名のオーバーフロー確認用コートです（限定・秋冬）',
        mainCategory: 'アウター',
        subCategory: 'とても長いサブカテゴリ名チェック',
        color: 'ベージュがかったやわらかいアイボリー',
        brand: 'とても長いブランド名オーバーフローチェック用',
        purchasePrice: 1234567,
        season: ['春', '夏', '秋', '冬'],
        scene: ['通勤', '休日', 'お出かけ', 'フォーマル'],
        trendTags: ['シアー素材', 'くすみカラー', 'オーバーサイズ'],
        wearCount: 3,
        memo: '長いメモテキストで折り返しとオーバーフローを確認します。',
      );
      await pumpDetail(tester,
          id: 'd-long', item: many, size: const Size(320, 3200), textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });
}
