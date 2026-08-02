import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/outfit.dart';
import 'package:closetta/data/repositories/outfit_repository.dart';
import 'package:closetta/features/outfits/screens/outfit_detail_screen.dart';
import 'package:closetta/features/outfits/screens/outfits_screen.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:closetta/shared/widgets/closetta_outfit_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-4 §32：提案タブ・コーデ一覧・コーデ詳細。

Outfit _outfit({
  String id = 'o1',
  String? name = '通勤コーデ',
  String? scene = '通勤',
  bool ai = false,
  bool favorite = false,
  String? comment,
  List<String> itemIds = const ['m1', 'm2', 'm5'],
}) =>
    Outfit(
      id: id,
      userId: 'u1',
      name: name,
      scene: scene,
      aiGenerated: ai,
      favorite: favorite,
      aiComment: comment,
      items: [
        for (final i in itemIds) OutfitItem(id: 'oi-$i', wardrobeItemId: i),
      ],
    );

/// toggleFavorite をブロック・失敗させる Fake。
class _FavoriteRepository extends OutfitRepository {
  _FavoriteRepository({this.gate, this.fail = false});
  final Completer<void>? gate;
  final bool fail;
  int calls = 0;

  @override
  Future<void> toggleFavorite(String outfitId, bool favorite) {
    calls++;
    if (fail) return Future.error(StateError('PostgrestException: secret'));
    return gate?.future ?? Future.value();
  }
}

GoRouter _router({Widget? initial}) => GoRouter(
      initialLocation: RouteNames.outfits,
      routes: [
        GoRoute(
            path: RouteNames.outfits,
            builder: (_, __) => initial ?? const OutfitScreen()),
        GoRoute(
            path: RouteNames.aiOutfit,
            builder: (_, __) => const Scaffold(body: Text('aiOutfit'))),
        GoRoute(
            path: RouteNames.outfitDetail,
            builder: (_, state) =>
                OutfitDetailScreen(outfit: state.extra as Outfit)),
        GoRoute(
            path: RouteNames.itemDetail,
            builder: (_, state) =>
                Scaffold(body: Text('itemDetail:${state.extra}'))),
        GoRoute(
            path: RouteNames.wearLog,
            builder: (_, state) =>
                Scaffold(body: Text('wearLog:${state.extra}'))),
      ],
    );

/// 一覧・詳細は縦に長いので、対象が見えるまで送ってからタップする。
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const [], Widget? initial}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(routerConfig: _router(initial: initial)),
  ));
  await tester.pumpAndSettle();
}

List<Override> _withOutfits({
  List<Outfit> saved = const [],
  List<Outfit> ai = const [],
}) =>
    [
      outfitsProvider.overrideWith(
          (ref, aiGenerated) async => aiGenerated == true ? ai : saved),
    ];

void main() {
  group('提案タブ（§3〜§5）', () {
    testWidgets('ヘッダーとAI作成CTA・切り替えが表示される', (tester) async {
      await _pump(tester, overrides: _withOutfits());

      expect(find.text('コーデ'), findsOneWidget);
      expect(find.text('手持ちの服をもっと楽しもう'), findsOneWidget);
      expect(find.text('今日のコーデをAIに相談'), findsOneWidget);
      expect(find.text('AIコーデを作る'), findsWidgets);
      expect(find.byKey(OutfitScreenKeys.savedTab), findsOneWidget);
      expect(find.byKey(OutfitScreenKeys.aiTab), findsOneWidget);
      // AppBar・FAB は使わない
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('AI作成CTAから生成画面へ遷移する', (tester) async {
      await _pump(tester, overrides: _withOutfits());

      await tester.tap(find.text('AIコーデを作る').first);
      await tester.pumpAndSettle();

      expect(find.text('aiOutfit'), findsOneWidget);
    });

    testWidgets('保存済み / AI提案を切り替えられる', (tester) async {
      await _pump(tester,
          overrides: _withOutfits(
            saved: [_outfit(name: '保存コーデ')],
            ai: [_outfit(id: 'o2', name: 'AIコーデ結果', ai: true)],
          ));

      expect(find.text('保存コーデ'), findsOneWidget);
      expect(find.text('AIコーデ結果'), findsNothing);

      await tester.tap(find.byKey(OutfitScreenKeys.aiTab));
      await tester.pumpAndSettle();

      expect(find.text('AIコーデ結果'), findsOneWidget);
      expect(find.text('保存コーデ'), findsNothing);
    });
  });

  group('一覧カード（§6）', () {
    testWidgets('画像・名前・シーンが表示される', (tester) async {
      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(find.text('通勤コーデ'), findsOneWidget);
      expect(find.text('通勤'), findsOneWidget);
      expect(find.byType(ClosettaOutfitItems), findsWidgets);
    });

    testWidgets('名前なしは「コーデ」になる', (tester) async {
      await _pump(tester,
          overrides: _withOutfits(saved: [_outfit(name: null, scene: null)]));

      expect(find.text('コーデ'), findsWidgets);
    });

    testWidgets('AI提案チップはAIコーデにだけ出る', (tester) async {
      await _pump(tester,
          overrides: _withOutfits(
            saved: [_outfit()],
            ai: [_outfit(id: 'o2', ai: true)],
          ));

      expect(find.widgetWithText(ClosettaChip, 'AI提案'), findsNothing);

      await tester.tap(find.byKey(OutfitScreenKeys.aiTab));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ClosettaChip, 'AI提案'), findsOneWidget);
    });

    testWidgets('削除済みアイテムIDが混じってもクラッシュしない', (tester) async {
      await _pump(tester,
          overrides: _withOutfits(
            saved: [
              _outfit(itemIds: const ['deleted-1', 'm1', 'deleted-2'])
            ],
          ));

      expect(tester.takeException(), isNull);
      expect(find.text('通勤コーデ'), findsOneWidget);
    });

    testWidgets('カードタップで詳細へ遷移する', (tester) async {
      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      await _tap(tester, find.text('通勤コーデ'));

      expect(find.byType(OutfitDetailScreen), findsOneWidget);
    });
  });

  group('お気に入り（§6.3）', () {
    testWidgets('切り替えでリポジトリが1回だけ呼ばれる（二重実行防止）', (tester) async {
      final gate = Completer<void>();
      final repo = _FavoriteRepository(gate: gate);
      await _pump(tester, overrides: [
        ..._withOutfits(saved: [_outfit()]),
        outfitRepositoryProvider.overrideWithValue(repo),
      ]);

      await tester.ensureVisible(find.byIcon(Icons.favorite_border));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pump();

      expect(repo.calls, 1);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('失敗しても例外全文を出さない', (tester) async {
      await _pump(tester, overrides: [
        ..._withOutfits(saved: [_outfit()]),
        outfitRepositoryProvider
            .overrideWithValue(_FavoriteRepository(fail: true)),
      ]);

      await tester.ensureVisible(find.byIcon(Icons.favorite_border));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('お気に入りを更新できませんでした。もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });
  });

  group('一覧の状態別UI（§7）', () {
    testWidgets('読み込み中はスケルトンで真っ白にならない', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          outfitsProvider
              .overrideWith((ref, ai) => Completer<List<Outfit>>().future),
        ],
        child: MaterialApp.router(routerConfig: _router()),
      ));
      await tester.pump();

      expect(find.byType(ClosettaOutfitItems), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('保存済み0件の空状態からAI画面へ遷移できる', (tester) async {
      await _pump(tester, overrides: _withOutfits());

      expect(find.text('保存したコーデはまだありません'), findsOneWidget);
      expect(find.text('気に入ったコーデを保存して、あとから見返せます'), findsOneWidget);

      await _tap(
          tester,
          find.descendant(
            of: find.byType(ClosettaEmptyState),
            matching: find.text('AIコーデを作る'),
          ));
      expect(find.text('aiOutfit'), findsOneWidget);
    });

    testWidgets('AI提案0件の空状態が出る', (tester) async {
      await _pump(tester, overrides: _withOutfits());

      await tester.tap(find.byKey(OutfitScreenKeys.aiTab));
      await tester.pumpAndSettle();

      expect(find.text('AI提案コーデはまだありません'), findsOneWidget);
      expect(find.text('手持ちのアイテムから、今日のコーデを作ってみましょう'), findsOneWidget);
    });

    testWidgets('読み込み失敗で例外全文を出さない', (tester) async {
      await _pump(tester, overrides: [
        outfitsProvider.overrideWith(
            (ref, ai) async => throw Exception('PostgrestException: secret')),
      ]);

      expect(find.text('コーデを読み込めませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.text('再読み込み'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });
  });

  group('コーデ詳細（§22〜§25）', () {
    Future<void> pumpDetail(WidgetTester tester, Outfit outfit,
        {List<Override> overrides = const []}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides,
        child: MaterialApp(home: OutfitDetailScreen(outfit: outfit)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('名前・シーン・AIチップ・使用アイテムが出る', (tester) async {
      await pumpDetail(tester, _outfit(ai: true, comment: 'この組み合わせが快適です'));

      expect(find.text('コーデ詳細'), findsOneWidget);
      expect(find.text('通勤コーデ'), findsOneWidget);
      expect(find.widgetWithText(ClosettaChip, '通勤'), findsOneWidget);
      expect(find.widgetWithText(ClosettaChip, 'AI提案'), findsOneWidget);
      expect(find.text('使用アイテム'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('このコーデのポイント'), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('このコーデのポイント'), findsOneWidget);
      expect(find.text('この組み合わせが快適です'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('AIコメントが無ければカードを出さない', (tester) async {
      await pumpDetail(tester, _outfit());
      expect(find.text('このコーデのポイント'), findsNothing);
    });

    testWidgets('アイテムが解決できないときは安全な案内を出す', (tester) async {
      await pumpDetail(tester, _outfit(itemIds: const ['nope-1']));
      expect(find.text('アイテム情報を表示できません'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('着用記録へ outfit_id と item_ids を渡す', (tester) async {
      await _pump(tester,
          initial: OutfitDetailScreen(outfit: _outfit()), overrides: const []);

      await _tap(tester, find.text('着用を記録'));

      expect(find.textContaining('outfit_id: o1'), findsOneWidget);
      expect(find.textContaining('m1'), findsOneWidget);
    });

    testWidgets('操作は縦配置で共有も出る（横3分割にしない）', (tester) async {
      await pumpDetail(tester, _outfit());

      expect(find.text('着用を記録'), findsOneWidget);
      expect(find.text('共有する'), findsOneWidget);
      expect(find.text('編集'), findsNothing);
      expect(find.text('削除'), findsNothing);
    });

    testWidgets('スコアを大きく強調しない', (tester) async {
      await pumpDetail(tester, _outfit());
      expect(find.textContaining('スコア'), findsNothing);
    });
  });

  group('レスポンシブ（§30）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(tester.takeException(), isNull);
      expect(find.text('通勤コーデ'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(tester.takeException(), isNull);
      expect(find.byType(OutfitScreen), findsOneWidget);
    });
  });

  group('不存在の固定（§32）', () {
    testWidgets('テーマ・アクセントカラー切替UIがない', (tester) async {
      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
      expect(find.text('ダークモード'), findsNothing);
    });

    testWidgets('コーデの編集・削除機能を追加していない', (tester) async {
      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
    });

    testWidgets('着用単価を表示していない', (tester) async {
      await _pump(tester, overrides: _withOutfits(saved: [_outfit()]));

      expect(find.textContaining('円/回'), findsNothing);
      expect(find.textContaining('1回コスト'), findsNothing);
    });
  });
}
