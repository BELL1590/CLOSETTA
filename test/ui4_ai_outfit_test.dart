import 'dart:async';

import 'package:closetta/core/constants/app_constants.dart';
import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/models/ai_suggestion.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/outfit_repository.dart';
import 'package:closetta/domain/services/ai_outfit_service.dart';
import 'package:closetta/features/ai_outfit/screens/ai_outfit_screen.dart';
import 'package:closetta/features/ai_outfit/widgets/ai_outfit_result_card.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:closetta/shared/widgets/closetta_outfit_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-4 §32：AIコーデ条件入力・生成・エラー・結果。

const _owned = <WardrobeItem>[
  WardrobeItem(id: 'm1', userId: 'u', itemName: '白ブラウス', mainCategory: 'トップス'),
  WardrobeItem(id: 'm2', userId: 'u', itemName: '黒パンツ', mainCategory: 'ボトムス'),
  WardrobeItem(id: 'm5', userId: 'u', itemName: '白スニーカー', mainCategory: '靴'),
];

const _result = AiOutfitResult(
  outfitTitle: '通勤きれいめコーデ',
  weatherSummary: 'くもり 24℃',
  items: [
    AiOutfitItem(itemId: 'm1', role: 'トップス', reason: '清潔感が出ます'),
    AiOutfitItem(itemId: 'm2', role: 'ボトムス', reason: '合わせやすいです'),
    AiOutfitItem(itemId: 'm5', role: '靴', reason: '歩きやすいです'),
  ],
  weatherPoint: '肌寒いので羽織りがあると安心です',
  styleComment: '落ち着いた印象にまとまります',
  caution: '足元が濡れやすい日は注意してください',
  score: 85,
);

/// 生成結果・失敗を差し替える Fake。
class _FakeAiOutfitService implements AiOutfitService {
  _FakeAiOutfitService({this.result, this.error, this.gate});

  final AiOutfitResult? result;
  final Object? error;
  final Completer<AiOutfitResult>? gate;
  int calls = 0;
  String? lastScene;
  String? lastMood;
  String? lastNote;
  bool? lastWeatherEnabled;

  @override
  String newRequestId() => 'req-test';

  @override
  Future<AiOutfitResult> generate({
    required String scene,
    String? requestId,
    String? note,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) {
    calls++;
    lastScene = scene;
    lastMood = mood;
    lastNote = note;
    lastWeatherEnabled = weatherEnabled;
    if (gate != null) return gate!.future;
    if (error != null) return Future.error(error!);
    return Future.value(result ?? _result);
  }

  @override
  List<({AiOutfitItem ai, WardrobeItem item})> resolveOwnedItems(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final map = {for (final i in ownedItems) i.id: i};
    return [
      for (final ai in result.items)
        if (map[ai.itemId] != null) (ai: ai, item: map[ai.itemId]!),
    ];
  }
}

/// 保存をブロック・失敗させる Fake。
class _FakeOutfitRepository extends OutfitRepository {
  _FakeOutfitRepository({this.fail = false});
  final bool fail;
  int saves = 0;

  @override
  Future<String> saveAiOutfit(AiOutfitResult result, {String? scene}) {
    saves++;
    if (fail) return Future.error(StateError('PostgrestException: secret'));
    return Future.value('saved-1');
  }
}

GoRouter _router() => GoRouter(
      initialLocation: RouteNames.aiOutfit,
      routes: [
        GoRoute(
            path: RouteNames.aiOutfit,
            builder: (_, __) => const AiOutfitScreen()),
        GoRoute(
            path: RouteNames.itemForm,
            builder: (_, __) => const Scaffold(body: Text('itemForm'))),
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

Future<void> _generate(WidgetTester tester) async {
  await tester.tap(find.text('AIでコーデを提案'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

void main() {
  group('条件入力（§8〜§15）', () {
    testWidgets('ヘッダー・クレジット・シーン・気分・追加リクエストが出る', (tester) async {
      await _pump(tester);

      expect(find.text('AIコーデ'), findsOneWidget);
      expect(find.text('手持ちのアイテムからコーデを提案します'), findsOneWidget);
      expect(find.textContaining('AI '), findsWidgets); // AiCreditChip
      expect(find.text('今日の天気を反映'), findsOneWidget);
      expect(find.text('どんな予定？'), findsOneWidget);
      expect(find.text('気分（任意）'), findsOneWidget);
      expect(find.text('追加リクエスト'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('シーンは単一選択・気分は再タップで解除できる', (tester) async {
      final svc = _FakeAiOutfitService();
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(svc),
      ]);

      await tester.ensureVisible(find.widgetWithText(ClosettaOptionChip, '休日'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ClosettaOptionChip, '休日'));
      await tester.pumpAndSettle();
      await tester
          .ensureVisible(find.widgetWithText(ClosettaOptionChip, 'カジュアル'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ClosettaOptionChip, 'カジュアル'));
      await tester.pumpAndSettle();

      await _generate(tester);
      expect(svc.lastScene, '休日');
      expect(svc.lastMood, 'カジュアル');
    });

    testWidgets('生成条件（天気ON/OFF・メモ）が service へ渡る', (tester) async {
      final svc = _FakeAiOutfitService();
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(svc),
      ]);

      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'たくさん歩きます');
      await tester.pumpAndSettle();

      await _generate(tester);
      expect(svc.lastWeatherEnabled, isFalse);
      expect(svc.lastNote, 'たくさん歩きます');
      expect(svc.lastScene, AppConstants.scenes.first); // 既定値は先頭
    });

    testWidgets('追加リクエストは200文字が上限', (tester) async {
      await _pump(tester);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.maxLength, 200);
    });
  });

  group('アイテム不足（§10）', () {
    testWidgets('3件未満では不足カードが出て生成ボタンが無効', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => [_owned.first]),
      ]);

      expect(find.text('AIコーデには3点以上の登録が必要です'), findsOneWidget);
      expect(find.text('現在1点・あと2点登録すると使えます'), findsOneWidget);

      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
    });

    testWidgets('アイテム追加へ遷移できる', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => [_owned.first]),
      ]);

      await tester.ensureVisible(find.text('アイテムを追加'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('アイテムを追加'));
      await tester.pumpAndSettle();
      expect(find.text('itemForm'), findsOneWidget);
    });

    testWidgets('アイテム取得失敗では生成可能と決めつけない', (tester) async {
      await _pump(tester, overrides: [
        allItemsProvider.overrideWith((ref) async => throw Exception('x')),
      ]);

      expect(find.text('アイテムを読み込めませんでした'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
    });
  });

  group('生成中（§16）', () {
    testWidgets('生成中はスケルトンが出て二重生成しない', (tester) async {
      final gate = Completer<AiOutfitResult>();
      final svc = _FakeAiOutfitService(gate: gate);
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(svc),
      ]);

      await tester.tap(find.text('AIでコーデを提案'));
      await tester.pump();
      await tester.pump();

      expect(find.text('AIがコーデを考えています'), findsWidgets);
      expect(find.text('手持ちの服と選んだ条件を確認しています…'), findsOneWidget);

      // 連打しても生成は1回だけ
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
      expect(svc.calls, 1);

      gate.complete(_result);
      await tester.pumpAndSettle();
    });
  });

  group('生成エラー（§17）', () {
    Future<void> pumpWithError(WidgetTester tester, Object error) async {
      await _pump(tester, overrides: [
        aiOutfitServiceProvider
            .overrideWithValue(_FakeAiOutfitService(error: error)),
      ]);
      await _generate(tester);
    }

    testWidgets('アイテム不足（サーバー側）', (tester) async {
      await pumpWithError(tester, const NotEnoughItemsError('x'));
      expect(find.text('アイテムが足りません'), findsOneWidget);
      expect(find.text('トップス・ボトムス・靴などを登録してからお試しください。'), findsOneWidget);
    });

    testWidgets('クレジット不足では返却済みと言わない', (tester) async {
      await pumpWithError(tester, const InsufficientCreditError('x'));
      expect(find.text('AIコーデの残り回数がありません'), findsOneWidget);
      expect(find.textContaining('返却'), findsNothing);
    });

    testWidgets('プロバイダー障害は返却済みと伝える', (tester) async {
      await pumpWithError(tester, const AiProviderError('x'));
      // Phase OPS-6 で Provider の状態を示唆する文言をやめ、
      // 見出しは他の失敗と同じ固定文言にした。
      expect(find.text('コーデを作成できませんでした'), findsOneWidget);
      expect(find.textContaining('AIクレジットは返却されています'), findsOneWidget);
      // Provider / Model / HTTP ステータスを出さない。
      expect(find.textContaining('接続'), findsNothing);
    });

    testWidgets('不正応答は返却済みと伝える', (tester) async {
      await pumpWithError(tester, const AiInvalidResponseError('x'));
      expect(find.text('コーデを作成できませんでした'), findsOneWidget);
      expect(find.textContaining('AIクレジットは返却されています'), findsOneWidget);
    });

    testWidgets('想定外エラーは例外全文を出さず、返却済みと断定しない', (tester) async {
      await pumpWithError(
          tester, StateError('PostgrestException: secret-detail'));

      expect(find.text('コーデを作成できませんでした'), findsOneWidget);
      expect(find.text('通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('返却'), findsNothing);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('secret-detail'), findsNothing);
      // 再試行できる
      expect(find.text('もう一度試す'), findsOneWidget);
    });
  });

  group('結果（§18〜§21）', () {
    Future<_FakeAiOutfitService> pumpResult(WidgetTester tester,
        {List<Override> overrides = const []}) async {
      final svc = _FakeAiOutfitService();
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(svc),
        ...overrides,
      ]);
      await _generate(tester);
      return svc;
    }

    testWidgets('タイトル・天気・アイテム・コメントが表示される', (tester) async {
      await pumpResult(tester);

      expect(find.byType(AiOutfitResultCard), findsOneWidget);
      expect(find.text('通勤きれいめコーデ'), findsOneWidget);
      expect(find.text('くもり 24℃'), findsOneWidget);
      expect(find.byType(ClosettaOutfitItems), findsWidgets);
      await tester.scrollUntilVisible(find.text('このコーデのポイント'), 150,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('落ち着いた印象にまとまります'), findsOneWidget);
    });

    testWidgets('空フィールドのカードは出さない', (tester) async {
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(_FakeAiOutfitService(
          result: const AiOutfitResult(
            outfitTitle: '',
            items: [AiOutfitItem(itemId: 'm1', role: '', reason: '')],
          ),
        )),
      ]);
      await _generate(tester);

      // タイトルが空なら既定文言
      expect(find.text('今日のコーデ'), findsOneWidget);
      expect(find.text('このコーデのポイント'), findsNothing);
      expect(find.text('天気のポイント'), findsNothing);
      expect(find.text('ひとこと'), findsNothing);
    });

    testWidgets('scoreを大きく強調しない', (tester) async {
      await pumpResult(tester);
      expect(find.textContaining('スコア'), findsNothing);
      expect(find.text('85'), findsNothing);
    });

    testWidgets('登録外item_idは結果に表示しない', (tester) async {
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(_FakeAiOutfitService(
          result: const AiOutfitResult(
            outfitTitle: 'テスト',
            items: [
              AiOutfitItem(itemId: 'm1', role: '', reason: ''),
              AiOutfitItem(itemId: 'not-owned', role: '', reason: ''),
            ],
          ),
        )),
      ]);
      await _generate(tester);

      expect(find.text('白ブラウス'), findsOneWidget);
      expect(find.textContaining('not-owned'), findsNothing);
    });

    testWidgets('操作は保存（全幅）＋別の提案・共有で横3分割にしない', (tester) async {
      await pumpResult(tester);

      expect(find.text('このコーデを保存'), findsOneWidget);
      expect(find.text('別の提案'), findsOneWidget);
      expect(find.text('共有する'), findsOneWidget);
      // 保存ボタンは全幅（別の提案・共有と同じ行に並ばない）
      final saveBox = tester.getRect(find.text('このコーデを保存'));
      final retryBox = tester.getRect(find.text('別の提案'));
      expect(saveBox.top, lessThan(retryBox.top));
    });

    testWidgets('別の提案で再生成し、保存状態がリセットされる', (tester) async {
      final svc = await pumpResult(tester);
      expect(svc.calls, 1);

      await tester.tap(find.text('別の提案'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(svc.calls, 2);
      expect(find.text('このコーデを保存'), findsOneWidget);
      expect(find.text('保存済み'), findsNothing);
    });

    testWidgets('保存は二重実行されず、成功後は保存済みになる', (tester) async {
      final repo = _FakeOutfitRepository();
      await pumpResult(tester, overrides: [
        outfitRepositoryProvider.overrideWithValue(repo),
      ]);

      await tester.tap(find.text('このコーデを保存'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(repo.saves, 1);
      expect(find.text('保存済み'), findsOneWidget);
      expect(find.text('コーデを保存しました'), findsOneWidget);

      // 保存済みは連打しても増えない
      await tester.tap(find.text('保存済み'));
      await tester.pumpAndSettle();
      expect(repo.saves, 1);
    });

    testWidgets('保存失敗で例外全文を出さない', (tester) async {
      await pumpResult(tester, overrides: [
        outfitRepositoryProvider
            .overrideWithValue(_FakeOutfitRepository(fail: true)),
      ]);

      await tester.tap(find.text('このコーデを保存'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));

      expect(
          find.text('コーデを保存できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });

    testWidgets('共有できるアイテムが0件でもクラッシュしない', (tester) async {
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(_FakeAiOutfitService(
          result: const AiOutfitResult(
            outfitTitle: 'テスト',
            items: [AiOutfitItem(itemId: 'gone', role: '', reason: '')],
          ),
        )),
      ]);
      await _generate(tester);

      await tester.tap(find.text('共有する'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.text('共有できるアイテムがありませんでした。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('レスポンシブ・不存在の固定（§30・§32）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(_FakeAiOutfitService()),
      ]);
      await _generate(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('このコーデを保存'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('AIコーデ'), findsOneWidget);
    });

    testWidgets('テーマ切替UI・自動保存がない', (tester) async {
      final repo = _FakeOutfitRepository();
      await _pump(tester, overrides: [
        aiOutfitServiceProvider.overrideWithValue(_FakeAiOutfitService()),
        outfitRepositoryProvider.overrideWithValue(repo),
      ]);
      await _generate(tester);

      // 生成しただけでは保存しない
      expect(repo.saves, 0);
      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
    });
  });
}
