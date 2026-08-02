import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/features/item_form/widgets/category_selector.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:closetta/features/item_form/widgets/subcategory_selector.dart';
import 'package:closetta/features/item_form/widgets/weather_tag_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-3 §28：アイテム登録・編集フォームの固定ブランドUI。

/// createItem / updateItem をブロックして「保存中」を観測する Fake。
class _BlockingRepository extends WardrobeRepository {
  final Completer<String> gate;
  _BlockingRepository(this.gate);

  @override
  Future<String> createItem(WardrobeItem item) => gate.future;

  @override
  Future<void> updateItem(String id, WardrobeItem item) => gate.future;
}

/// createItem が必ず失敗する Fake（保存失敗の文言確認用）。
class _FailingRepository extends WardrobeRepository {
  @override
  Future<String> createItem(WardrobeItem item) =>
      Future.error(StateError('PostgrestException: secret-detail'));
}

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: home),
    );

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 150,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

const _editItem = WardrobeItem(
  id: 'e1',
  userId: 'u1',
  itemName: '白のリネンブラウス',
  mainCategory: 'トップス',
  subCategory: 'ブラウス',
  color: 'アイボリー',
  brand: 'デモブランド',
  season: ['春', '夏'],
  scene: ['通勤'],
  memo: '合わせやすい',
  isWaterproof: true,
);

void main() {
  group('画面構成（§3・§4）', () {
    testWidgets('新規はヘッダー「アイテムを追加」と主要セクションが並ぶ', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(find.text('アイテムを追加'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      // 戻るボタンはヘッダー左
      expect(find.byTooltip('戻る'), findsOneWidget);
      // セクション見出し（縦に長いので順に送りながら確認する）
      for (final title in const [
        '基本情報',
        'カテゴリ',
        'いつ着る？',
        '購入・管理情報',
        'アイテムの特徴',
      ]) {
        await _scrollTo(tester, find.text(title));
        expect(find.text(title), findsOneWidget, reason: title);
      }
    });

    testWidgets('編集はヘッダー「アイテムを編集」で既存値が入る', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen(item: _editItem)));
      await tester.pumpAndSettle();

      expect(find.text('アイテムを編集'), findsOneWidget);
      expect(find.text('アイテムを追加'), findsNothing);
      await _scrollTo(tester, find.text('基本情報'));
      expect(find.text('白のリネンブラウス'), findsWidgets);
      expect(find.text('アイボリー'), findsWidgets);
    });

    testWidgets('prefill の値が引き継がれる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen(prefill: _editItem)));
      await tester.pumpAndSettle();

      // 新規モードのまま初期値が入る
      expect(find.text('アイテムを追加'), findsOneWidget);
      await _scrollTo(tester, find.text('基本情報'));
      expect(find.text('白のリネンブラウス'), findsWidgets);
    });
  });

  group('写真セクション（§5）', () {
    testWidgets('写真なしはプレースホルダーと明示ボタンが出る', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(find.text('アイテムの写真を追加'), findsOneWidget);
      expect(find.text('写真があるとAIで入力を補助できます'), findsOneWidget);
      expect(find.text('写真を選ぶ'), findsOneWidget);
    });

    testWidgets('写真未選択ではAI入力補助セクションを出さない', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(find.text('AI入力補助'), findsNothing);
      expect(find.text('AIで情報を入力'), findsNothing);
    });
  });

  group('カテゴリ（§8）', () {
    testWidgets('カテゴリはピル型チップで選べる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(CategorySelector));
      expect(find.byKey(CategorySelector.chipKey('トップス')), findsOneWidget);
      expect(find.byKey(CategorySelector.chipKey('靴')), findsOneWidget);
    });

    testWidgets('カテゴリ変更でサブカテゴリがリセットされる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen(item: _editItem)));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(SubcategorySelector));
      // 初期はブラウスが選択中
      expect(find.byKey(SubcategorySelector.chipKey('ブラウス')), findsOneWidget);

      await _scrollTo(tester, find.byType(CategorySelector));
      await tester.tap(find.byKey(CategorySelector.chipKey('靴')));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(SubcategorySelector));
      // 靴の候補へ切り替わり、トップス用は消える
      expect(find.byKey(SubcategorySelector.chipKey('スニーカー')), findsOneWidget);
      expect(find.byKey(SubcategorySelector.chipKey('ブラウス')), findsNothing);
      // 未設定へ戻っている
      final none = tester
          .widget<ClosettaOptionChip>(find.byKey(SubcategorySelector.noneKey));
      expect(none.selected, isTrue);
    });

    testWidgets('未知のサブカテゴリ値でもクラッシュせず残る', (tester) async {
      const item = WardrobeItem(
        id: 'x1',
        userId: 'u',
        mainCategory: 'トップス',
        subCategory: '半袖T',
      );
      await tester.pumpWidget(_app(const ItemFormScreen(item: item)));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(SubcategorySelector));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('半袖T'), findsWidgets);
    });
  });

  group('季節・シーン・特徴（§9・§11）', () {
    testWidgets('季節・シーンを複数選択できる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('いつ着る？'));
      await tester.tap(find.widgetWithText(ClosettaOptionChip, '春'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ClosettaOptionChip, '夏'));
      await tester.pumpAndSettle();

      final spring = tester.widget<ClosettaOptionChip>(
          find.widgetWithText(ClosettaOptionChip, '春'));
      final summer = tester.widget<ClosettaOptionChip>(
          find.widgetWithText(ClosettaOptionChip, '夏'));
      expect(spring.selected, isTrue);
      expect(summer.selected, isTrue);
    });

    testWidgets('特徴（天候適性）タグを選択できる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(WeatherTagSelector));
      await tester.tap(find.byKey(WeatherTagSelector.chipKey('防水性')));
      await tester.pumpAndSettle();

      final chip = tester.widget<ClosettaOptionChip>(
          find.byKey(WeatherTagSelector.chipKey('防水性')));
      expect(chip.selected, isTrue);
    });

    testWidgets('編集では既存の特徴タグが選択状態になる', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen(item: _editItem)));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.byType(WeatherTagSelector));
      final chip = tester.widget<ClosettaOptionChip>(
          find.byKey(WeatherTagSelector.chipKey('防水性')));
      expect(chip.selected, isTrue);
    });
  });

  group('保存エリア（§13）', () {
    testWidgets('新規は「アイテムを登録」・編集は「変更を保存」', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();
      expect(find.text('アイテムを登録'), findsOneWidget);

      await tester.pumpWidget(_app(const ItemFormScreen(item: _editItem)));
      await tester.pumpAndSettle();
      expect(find.text('変更を保存'), findsOneWidget);
    });

    testWidgets('保存エリアは固定表示され、白背景に薄い境界を持つ', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(find.byType(ClosettaFormBottomBar), findsOneWidget);
      final box = tester.widget<DecoratedBox>(find
          .descendant(
            of: find.byType(ClosettaFormBottomBar),
            matching: find.byType(DecoratedBox),
          )
          .first);
      final deco = box.decoration as BoxDecoration;
      expect(deco.color, ClosettaBrand.surface);
    });

    testWidgets('保存中は二重送信できず、段階表示が出る', (tester) async {
      final gate = Completer<String>();
      await tester.pumpWidget(_app(
        const ItemFormScreen(),
        overrides: [
          wardrobeRepositoryProvider
              .overrideWithValue(_BlockingRepository(gate)),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('アイテムを登録'));
      await tester.pump();

      expect(find.text('アイテム情報を登録しています...'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);

      gate.complete('mock-id');
      await tester.pump();
    });

    testWidgets('保存失敗で例外全文を表示しない', (tester) async {
      await tester.pumpWidget(_app(
        const ItemFormScreen(),
        overrides: [
          wardrobeRepositoryProvider.overrideWithValue(_FailingRepository()),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('アイテムを登録'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('保存できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('secret-detail'), findsNothing);
    });
  });

  group('利用上限（§10・§28）', () {
    testWidgets('編集は件数上限でブロックされない', (tester) async {
      // 上限到達の使用状況でも、編集は _checkUsageLimits で止まらない。
      final gate = Completer<String>();
      await tester.pumpWidget(_app(
        const ItemFormScreen(item: _editItem),
        overrides: [
          wardrobeRepositoryProvider
              .overrideWithValue(_BlockingRepository(gate)),
          usageSummaryProvider.overrideWith((ref) async => const UsageSummary(
                itemCount: 30,
                imageCount: 0,
                storageBytes: 0,
                maxItems: 30,
                maxStorageBytes: 1000,
                isPremium: false,
                plan: 'free',
              )),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('変更を保存'));
      await tester.pump();

      // 上限メッセージは出ず、保存処理が進む
      expect(find.textContaining('登録上限'), findsNothing);
      expect(find.text('アイテム情報を登録しています...'), findsOneWidget);

      gate.complete('mock-id');
      await tester.pump();
    });
  });

  group('レスポンシブ（§25）', () {
    testWidgets('320px幅でもOverflowしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('アイテムを登録'), findsOneWidget);
    });

    testWidgets('フォント1.5倍でもOverflowしない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ClosettaFormBottomBar), findsOneWidget);
    });

    testWidgets('キーボード表示でも保存導線が残る', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
        child: _app(const ItemFormScreen()),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ClosettaFormBottomBar), findsOneWidget);
      expect(find.text('アイテムを登録'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('不存在の固定（§28）', () {
    testWidgets('テーマ・アクセントカラー変更UIがない', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen()));
      await tester.pumpAndSettle();

      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
      expect(find.text('ダークモード'), findsNothing);
    });

    testWidgets('着用単価を一般UIへ復活させていない', (tester) async {
      await tester.pumpWidget(_app(const ItemFormScreen(item: _editItem)));
      await tester.pumpAndSettle();

      expect(find.textContaining('円/回'), findsNothing);
      expect(find.textContaining('1回コスト'), findsNothing);
    });
  });

  group('ルート維持', () {
    test('登録・編集のルート定義は変わらない', () {
      expect(RouteNames.itemForm, '/item-form');
      expect(RouteNames.itemDetail, '/item-detail');
    });
  });
}
