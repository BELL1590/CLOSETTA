import 'dart:io';
import 'dart:typed_data';

import 'package:closetta/data/models/share_card_payload.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/share_card/widgets/share_card_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

WardrobeItem _item({
  String id = 'i1',
  String? name,
  String main = 'トップス',
  String? sub,
  String? color,
  List<String> seasons = const [],
  List<String> scenes = const [],
  List<String> trend = const [],
}) {
  return WardrobeItem(
    id: id,
    userId: 'u1',
    itemName: name,
    mainCategory: main,
    subCategory: sub,
    color: color,
    season: seasons,
    scene: scenes,
    trendTags: trend,
  );
}

Widget _wrap(Widget child) => ProviderScope(
      child: MaterialApp(home: Scaffold(body: child)),
    );

/// 1x1 の最小 PNG（画像プロバイダのテスト用）。
Uint8List _tinyPng() => Uint8List.fromList(const [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
      0x00,
      0x00,
      0x0D,
      0x49,
      0x48,
      0x44,
      0x52,
      0x00,
      0x00,
      0x00,
      0x01,
      0x00,
      0x00,
      0x00,
      0x01,
      0x08,
      0x06,
      0x00,
      0x00,
      0x00,
      0x1F,
      0x15,
      0xC4,
      0x89,
      0x00,
      0x00,
      0x00,
      0x0A,
      0x49,
      0x44,
      0x41,
      0x54,
      0x78,
      0x9C,
      0x63,
      0x00,
      0x01,
      0x00,
      0x00,
      0x05,
      0x00,
      0x01,
      0x0D,
      0x0A,
      0x2D,
      0xB4,
      0x00,
      0x00,
      0x00,
      0x00,
      0x49,
      0x45,
      0x4E,
      0x44,
      0xAE,
      0x42,
      0x60,
      0x82,
    ]);

void main() {
  group('ShareCardPayload', () {
    test('fromItem はアイテムの実データを反映する', () {
      final p = ShareCardPayload.fromItem(_item(
        name: '白シャツ',
        main: 'トップス',
        sub: 'シャツ',
        color: '白',
        seasons: const ['春', '夏'],
        scenes: const ['通勤'],
        trend: const ['シアー素材'],
      ));
      expect(p.type, ShareCardType.item);
      expect(p.title, '白シャツ');
      expect(p.subtitle, 'トップス / シャツ');
      expect(p.category, 'トップス');
      expect(p.subCategory, 'シャツ');
      expect(p.colors, ['白']);
      expect(p.seasons, ['春', '夏']);
      expect(p.trendTags, ['シアー素材']);
    });

    test('fromItem は itemName 空ならカテゴリをタイトルにし、サブなしならカテゴリのみ', () {
      final p = ShareCardPayload.fromItem(_item(name: '  ', main: 'バッグ'));
      expect(p.title, 'バッグ');
      expect(p.subtitle, 'バッグ');
      expect(p.subCategory, isNull);
      expect(p.colors, isEmpty);
    });

    test('fromWearLog は trend_tags を横断で重複排除して集約する', () {
      final p = ShareCardPayload.fromWearLog(
        dateLabel: '2026年7月10日',
        items: [
          _item(id: 'a', name: 'A', trend: const ['リネン', 'シアー素材']),
          _item(id: 'b', name: 'B', trend: const ['リネン', 'ワイドパンツ']),
        ],
        memo: 'ランチ',
      );
      expect(p.type, ShareCardType.wearLog);
      expect(p.title, '今日のコーデ記録'); // タイトル固定・日付は dateLabel
      expect(p.dateLabel, '2026年7月10日');
      expect(p.itemNames, ['A', 'B']);
      expect(p.trendTags, ['リネン', 'シアー素材', 'ワイドパンツ']);
      expect(p.memo, 'ランチ');
    });

    test('fromOutfit はタイトルを整形し、gridItems は最大4件', () {
      final p = ShareCardPayload.fromOutfit(
        title: '真夏日の通勤も快適に！ 涼やかモードカジュアルコーデ',
        items: [
          for (var i = 0; i < 6; i++) _item(id: 'o$i', name: 'アイテム$i'),
        ],
      );
      expect(p.title, '涼やか通勤コーデ');
      expect(p.gridItems.length, 4);
      expect(p.itemNames.length, 6); // 名前一覧は全件保持（表示側で省略）
    });

    test('displayTrendTags は最大3件・空なら空', () {
      expect(
        ShareCardPayload.fromItem(
                _item(trend: const ['t1', 't2', 't3', 't4', 't5']))
            .displayTrendTags,
        ['t1', 't2', 't3'],
      );
      expect(ShareCardPayload.fromItem(_item()).displayTrendTags, isEmpty);
    });

    test('画像パス/URL の getter を保持する', () {
      const withPath = WardrobeItem(
        id: 'p1',
        userId: 'u1',
        mainCategory: 'トップス',
        imageStoragePath: 'user/p1.jpg',
      );
      final p = ShareCardPayload.fromItem(withPath);
      expect(p.imageStoragePath, 'user/p1.jpg');
      expect(p.imageUrl, isNull);

      const withUrl = WardrobeItem(
        id: 'p2',
        userId: 'u1',
        mainCategory: 'トップス',
        imageUrl: 'https://example.com/p2.jpg',
      );
      final p2 = ShareCardPayload.fromItem(withUrl);
      expect(p2.imageUrl, 'https://example.com/p2.jpg');
      expect(p2.imageStoragePath, isNull);
    });
  });

  group('ShareCardContent', () {
    testWidgets('trend_tags があればピルで表示する（# 付き）', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(
          type: ShareCardType.item,
          title: '白シャツ',
          subtitle: 'トップス / シャツ',
          category: 'トップス',
          subCategory: 'シャツ',
          colors: ['白'],
          seasons: ['春', '夏'],
          trendTags: ['シアー素材', 'リネン'],
        ),
      )));
      expect(find.text('白シャツ'), findsOneWidget);
      expect(find.text('#シアー素材'), findsOneWidget);
      expect(find.text('#リネン'), findsOneWidget);
      // カテゴリ・色・季節も表示される
      expect(find.text('トップス / シャツ'), findsOneWidget);
      expect(find.text('白'), findsOneWidget);
      expect(find.text('春'), findsOneWidget);
      // CLOSETTA 透かし
      expect(find.text('my closet, my style.'), findsOneWidget);
      expect(find.text('#CLOSETTA'), findsOneWidget);
    });

    testWidgets('trend_tags が空ならトレンド行を表示しない', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(type: ShareCardType.item, title: 'バッグ'),
      )));
      expect(find.text('🔥'), findsNothing);
      expect(find.textContaining('#'), findsWidgets); // #CLOSETTA は出る
      expect(find.text('#シアー素材'), findsNothing);
    });

    testWidgets('trend_tags は4件以上でも3件までしか出さない', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(
          type: ShareCardType.item,
          title: 'X',
          trendTags: ['タグ1', 'タグ2', 'タグ3', 'タグ4'],
        ),
      )));
      expect(find.text('#タグ3'), findsOneWidget);
      expect(find.text('#タグ4'), findsNothing);
    });

    testWidgets('画像なし（image=null）でも placeholder で描画できる', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(type: ShareCardType.item, title: '画像なし'),
      )));
      expect(find.text('画像なし'), findsOneWidget);
      expect(find.byIcon(Icons.checkroom), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('images を渡すと Image ウィジェットで表示する', (tester) async {
      final img = MemoryImage(_tinyPng());
      await tester.pumpWidget(_wrap(ShareCardContent(
        payload:
            const ShareCardPayload(type: ShareCardType.item, title: '画像あり'),
        images: [img],
      )));
      final images = tester.widgetList<Image>(find.byType(Image));
      expect(images.any((w) => identical(w.image, img)), isTrue);
      // placeholder アイコンは出ない
      expect(find.byIcon(Icons.checkroom), findsNothing);
    });
  });

  group('sortShareCardItemsForGrid（カテゴリ順・共有カード専用）', () {
    test('トップス → ボトムス → 靴 → バッグ の順になる', () {
      final input = [
        _item(id: 'a', name: 'バッグ1', main: 'バッグ'),
        _item(id: 'b', name: '靴1', main: '靴'),
        _item(id: 'c', name: 'パンツ1', main: 'ボトムス'),
        _item(id: 'd', name: 'シャツ1', main: 'トップス'),
      ];
      final sorted = sortShareCardItemsForGrid(input);
      expect(sorted.map((e) => e.itemName).toList(),
          ['シャツ1', 'パンツ1', '靴1', 'バッグ1']);
      // 元リストは破壊しない
      expect(input.first.itemName, 'バッグ1');
    });

    test('アウターが先頭・ワンピースはトップスとボトムスの間', () {
      final sorted = sortShareCardItemsForGrid([
        _item(id: 'a', name: 'P', main: 'ボトムス'),
        _item(id: 'b', name: 'W', main: 'ワンピース'),
        _item(id: 'c', name: 'T', main: 'トップス'),
        _item(id: 'd', name: 'J', main: 'アウター'),
      ]);
      expect(sorted.map((e) => e.itemName).toList(), ['J', 'T', 'W', 'P']);
    });

    test('小物はバッグの後ろ・未知カテゴリは最後', () {
      final sorted = sortShareCardItemsForGrid([
        _item(id: 'a', name: 'X', main: '謎カテゴリ'),
        _item(id: 'b', name: 'K', main: '小物'),
        _item(id: 'c', name: 'B', main: 'バッグ'),
      ]);
      expect(sorted.map((e) => e.itemName).toList(), ['B', 'K', 'X']);
    });

    test('同カテゴリ内は元の順番を維持（stable）', () {
      final sorted = sortShareCardItemsForGrid([
        _item(id: 'a', name: 'T1', main: 'トップス'),
        _item(id: 'b', name: 'B1', main: 'バッグ'),
        _item(id: 'c', name: 'T2', main: 'トップス'),
        _item(id: 'd', name: 'T3', main: 'トップス'),
      ]);
      expect(sorted.map((e) => e.itemName).toList(), ['T1', 'T2', 'T3', 'B1']);
    });

    test('gridItems / itemNames がカテゴリ順になる（fromOutfit / fromWearLog）', () {
      final input = [
        _item(id: 'a', name: 'バッグ1', main: 'バッグ'),
        _item(id: 'b', name: '靴1', main: '靴'),
        _item(id: 'c', name: 'パンツ1', main: 'ボトムス'),
        _item(id: 'd', name: 'シャツ1', main: 'トップス'),
        _item(id: 'e', name: '小物1', main: '小物'),
      ];
      final outfit = ShareCardPayload.fromOutfit(title: 'コーデ', items: input);
      expect(outfit.gridItems.map((e) => e.itemName).toList(),
          ['シャツ1', 'パンツ1', '靴1', 'バッグ1']); // 最大4件維持
      expect(outfit.itemNames, ['シャツ1', 'パンツ1', '靴1', 'バッグ1', '小物1']);

      final log =
          ShareCardPayload.fromWearLog(dateLabel: '2026.07.10', items: input);
      expect(log.gridItems.map((e) => e.itemName).toList(),
          ['シャツ1', 'パンツ1', '靴1', 'バッグ1']);
      expect(log.itemNames.first, 'シャツ1');
    });

    test('itemNames は name 空なら subCategory 優先（カテゴリ生表示を避ける）', () {
      final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: [
        _item(id: 'a', name: '', main: 'トップス', sub: 'Tシャツ'),
        _item(id: 'b', name: '', main: 'ボトムス', sub: 'ワイドパンツ'),
        _item(id: 'c', name: '', main: '靴', sub: 'スニーカー'),
        _item(
            id: 'd',
            name: 'aeae clothes archive ドローストリングバッグ',
            main: 'バッグ',
            sub: 'ドローストリングバッグ'),
      ]);
      // カテゴリ順 + 表示名整形
      expect(p.itemNames, ['Tシャツ', 'ワイドパンツ', 'スニーカー', 'ドローストリングバッグ']);
    });
  });

  group('compactShareItemName（共有カード表示名）', () {
    test('name があれば name を使う', () {
      expect(
          compactShareItemName(
              name: 'お気に入りニット', category: 'トップス', subCategory: 'ニット'),
          'お気に入りニット');
    });

    test('ブランド前置きの長い名前は代表パターンに短縮', () {
      expect(
          compactShareItemName(
              name: 'aeae clothes archive ドローストリングバッグ',
              category: 'バッグ',
              subCategory: 'ドローストリングバッグ'),
          'ドローストリングバッグ');
    });

    test('パターン非該当の18文字超は…で短縮', () {
      final r = compactShareItemName(
          name: 'あ' * 25, category: 'トップス', subCategory: null);
      expect(r.endsWith('…'), true);
      expect(r.runes.length, 19);
    });

    test('name 空なら subCategory を優先', () {
      expect(
          compactShareItemName(
              name: '', category: 'ボトムス', subCategory: 'ワイドパンツ'),
          'ワイドパンツ');
      expect(
          compactShareItemName(name: null, category: '靴', subCategory: 'スニーカー'),
          'スニーカー');
    });

    test('name/subCategory 空なら category（靴→シューズ・空→アイテム）', () {
      expect(
          compactShareItemName(name: null, category: 'トップス', subCategory: null),
          'トップス');
      expect(compactShareItemName(name: '', category: '靴', subCategory: ''),
          'シューズ');
      expect(
          compactShareItemName(name: null, category: null, subCategory: null),
          'アイテム');
    });
  });

  group('shareCardImageFitForCategory', () {
    test('服系は cover', () {
      for (final c in ['トップス', 'ボトムス', 'アウター', 'ワンピース', '防寒具', '雨具']) {
        expect(shareCardImageFitForCategory(c), BoxFit.cover, reason: c);
      }
    });
    test('靴・バッグ・小物は contain', () {
      for (final c in ['靴', 'バッグ', '小物']) {
        expect(shareCardImageFitForCategory(c), BoxFit.contain, reason: c);
      }
    });
    test('未知カテゴリは cover', () {
      expect(shareCardImageFitForCategory('謎'), BoxFit.cover);
      expect(shareCardImageFitForCategory(null), BoxFit.cover);
    });
  });

  group('shareCardImageFit（枠サイズ考慮）', () {
    BoxFit fit(String? c, ShareCardImageSlotSize s) =>
        shareCardImageFit(category: c, slotSize: s);
    test('大枠: 服=cover / 靴・バッグ=contain', () {
      expect(fit('トップス', ShareCardImageSlotSize.large), BoxFit.cover);
      expect(fit('靴', ShareCardImageSlotSize.large), BoxFit.contain);
      expect(fit('バッグ', ShareCardImageSlotSize.large), BoxFit.contain);
    });
    test('小枠: 全カテゴリ cover（靴/バッグ/小物も）', () {
      for (final c in ['靴', 'バッグ', '小物', 'トップス']) {
        expect(fit(c, ShareCardImageSlotSize.small), BoxFit.cover, reason: c);
      }
    });
    test('padding: 小枠=0 / 大枠contain=4 / 大枠cover=0', () {
      expect(
          shareCardImagePadding(
              category: '靴', slotSize: ShareCardImageSlotSize.small),
          EdgeInsets.zero);
      expect(
          shareCardImagePadding(
              category: '靴', slotSize: ShareCardImageSlotSize.large),
          const EdgeInsets.all(4));
      expect(
          shareCardImagePadding(
              category: 'トップス', slotSize: ShareCardImageSlotSize.large),
          EdgeInsets.zero);
    });
  });

  group('compactShareTitle', () {
    test('固定変換（通勤/デート/カフェ/きれいめ）', () {
      expect(compactShareTitle('真夏日の通勤も快適に！ 涼やかモードカジュアルコーデ'), '涼やか通勤コーデ');
      expect(compactShareTitle('週末のデートにおすすめの装い'), 'お出かけデートコーデ');
      expect(compactShareTitle('カフェ巡りスタイル'), 'カフェコーデ');
      expect(compactShareTitle('夏のきれいめカジュアル'), 'きれいめコーデ');
    });

    test('長いタイトルは14文字+…に短縮', () {
      final r = compactShareTitle('とてもとてもとても長いタイトルのコーデ提案です');
      expect(r.endsWith('…'), true);
      expect(r.runes.length, 15);
    });

    test('短いタイトルはそのまま', () {
      expect(compactShareTitle('今日のコーデ'), '今日のコーデ');
    });
  });

  group('グリッド型カード（コーデ/着用記録）', () {
    List<WardrobeItem> genItems(int n) => [
          for (var i = 0; i < n; i++) _item(id: 'g$i', name: 'アイテム$i'),
        ];

    testWidgets('画像は最大4枚のグリッド（5件でも4タイル）・落ちない', (tester) async {
      final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: genItems(5));
      await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
      expect(find.byIcon(Icons.checkroom), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('1〜3枚でも枚数分のタイルで落ちない', (tester) async {
      for (final n in [1, 2, 3]) {
        final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: genItems(n));
        await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
        expect(find.byIcon(Icons.checkroom), findsNWidgets(n), reason: '$n枚');
        expect(tester.takeException(), isNull, reason: '$n枚');
      }
    });

    testWidgets('長いタイトルは短縮され、英字種別ラベルが出ない', (tester) async {
      final p = ShareCardPayload.fromOutfit(
        title: '真夏日の通勤も快適に！ 涼やかモードカジュアルコーデ',
        items: genItems(2),
      );
      await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
      expect(find.text('涼やか通勤コーデ'), findsOneWidget);
      expect(find.text('OUTFIT'), findsNothing);
      expect(find.textContaining("TODAY'S"), findsNothing);
    });

    testWidgets('アイテム名は商品名の縦リスト・5件以上は「ほかN点」', (tester) async {
      final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: genItems(5));
      await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
      for (var i = 0; i < 4; i++) {
        expect(find.text('アイテム$i'), findsOneWidget);
      }
      expect(find.text('アイテム4'), findsNothing);
      expect(find.text('ほか1点'), findsOneWidget);
    });

    testWidgets('着用記録：日付・「今日のコーデ記録」・メモが表示される', (tester) async {
      final p = ShareCardPayload.fromWearLog(
          dateLabel: '2026.07.10', items: genItems(2), memo: '友達とカフェランチ');
      await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
      expect(find.text('2026.07.10'), findsOneWidget);
      expect(find.text('今日のコーデ記録'), findsOneWidget);
      expect(find.textContaining('メモ: 友達とカフェランチ'), findsOneWidget);
    });

    testWidgets('カテゴリ別に BoxFit（服=cover / バッグ=contain）を適用する', (tester) async {
      final img = MemoryImage(_tinyPng());
      final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: [
        _item(id: 't', name: 'トップスA', main: 'トップス'),
        _item(id: 'b', name: 'バッグA', main: 'バッグ'),
      ]);
      // gridItems はカテゴリ順（トップス→バッグ）。同順で画像を渡す。
      await tester.pumpWidget(_wrap(ShareCardContent(
        payload: p,
        images: [img, img],
      )));
      final fits = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => w.fit)
          .toList();
      expect(fits.contains(BoxFit.cover), isTrue);
      expect(fits.contains(BoxFit.contain), isTrue);
    });

    testWidgets('小枠の靴/バッグは cover、大枠の靴/バッグは contain', (tester) async {
      final img = MemoryImage(_tinyPng());
      // 服なしの小物系4枚 → 靴(大),バッグ(大),小物(小),小物(小)
      final p = ShareCardPayload.fromOutfit(title: 'コーデ', items: [
        _item(id: 's', name: '靴A', main: '靴'),
        _item(id: 'b', name: 'バッグA', main: 'バッグ'),
        _item(id: 'k1', name: '小物A', main: '小物'),
        _item(id: 'k2', name: '小物B', main: '小物'),
      ]);
      await tester.pumpWidget(_wrap(ShareCardContent(
        payload: p,
        images: [img, img, img, img],
      )));
      final fits = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => w.fit)
          .toList();
      // 大枠の靴/バッグ = contain（2枚）、小枠の小物 = cover（2枚）
      expect(fits.where((f) => f == BoxFit.contain).length, 2);
      expect(fits.where((f) => f == BoxFit.cover).length, 2);
    });

    testWidgets('weatherLabel の長文をカードに出さない', (tester) async {
      final p = ShareCardPayload.fromOutfit(
          title: 'コーデ',
          items: genItems(2),
          weatherLabel: '埼玉県草加市でのデート、最高気温31.8℃の蒸し暑い一日');
      await tester.pumpWidget(_wrap(ShareCardContent(payload: p)));
      expect(find.textContaining('天気'), findsNothing);
      expect(find.textContaining('31.8'), findsNothing);
    });
  });

  group('Phase 5.36 導線の guardrail（ソース検査）', () {
    String read(String p) => File(p).readAsStringSync();

    test('旧プレースホルダー画面・Widget・ルートは削除されている', () {
      expect(
          File('lib/features/share_card/screens/share_card_screen.dart')
              .existsSync(),
          false);
      expect(
          File('lib/features/share_card/widgets/share_card_preview.dart')
              .existsSync(),
          false);
      expect(read('lib/core/router/route_names.dart').contains('shareCard'),
          false);
      expect(
          read('lib/core/router/app_router.dart').contains('ShareCardScreen'),
          false);
    });

    test('Home に共有カードの generic 導線が無い（UI-1 でクイックアクションも廃止）', () {
      expect(
          File('lib/features/home/widgets/quick_action_grid.dart').existsSync(),
          false);
      for (final f
          in Directory('lib/features/home').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        expect(src.contains('RouteNames.shareCard'), false, reason: f.path);
        expect(src.contains('共有カード'), false, reason: f.path);
      }
    });

    test('アイテム詳細に共有カード導線がある', () {
      final s = read('lib/features/closet/screens/item_detail_screen.dart');
      expect(s.contains('showShareCardSheet'), true);
      expect(s.contains('ShareCardPayload.fromItem'), true);
    });

    test('着用記録に共有カード導線がある', () {
      final s = read('lib/features/wear_log/screens/wear_log_screen.dart');
      expect(s.contains('showShareCardSheet'), true);
      expect(s.contains('ShareCardPayload.fromWearLog'), true);
    });

    test('AIコーデ・コーデ詳細は新フローへ差し替え済み（旧ルート未使用）', () {
      final ai = read('lib/features/ai_outfit/screens/ai_outfit_screen.dart');
      final od = read('lib/features/outfits/screens/outfit_detail_screen.dart');
      expect(ai.contains('showShareCardSheet'), true);
      expect(ai.contains('RouteNames.shareCard'), false);
      expect(od.contains('showShareCardSheet'), true);
      expect(od.contains('RouteNames.shareCard'), false);
    });

    test('共有フローは PNG生成＋share_plus・ローディング/失敗文言を持つ', () {
      final sheet = read('lib/features/share_card/share_card_sheet.dart');
      expect(sheet.contains('renderToFile'), true);
      expect(sheet.contains('shareImage'), true);
      expect(sheet.contains('共有カードを作成しています...'), true);
      expect(sheet.contains('共有カードの作成に失敗しました。もう一度お試しください。'), true);
      final render = read('lib/domain/services/share_card_render_service.dart');
      // share_plus 12+ の API（OS標準共有シート）
      expect(render.contains('SharePlus.instance.share'), true);
    });

    test('キャプチャ前に画像を precache して安定化する', () {
      final sheet = read('lib/features/share_card/share_card_sheet.dart');
      expect(sheet.contains('precacheImage'), true);
      // 署名付きURLを解決してから使う（storagePath→signed URL）
      expect(sheet.contains('wardrobeSignedUrlProvider'), true);
      // 画像読み込み失敗でも共有を継続する（catch）
      expect(sheet.contains('画像読み込み失敗でも継続'), true);
    });

    test('共有時に AI を呼ばない（share-card-text / generateText 不使用）', () {
      final sheet = read('lib/features/share_card/share_card_sheet.dart');
      expect(sheet.contains('generateText'), false);
      expect(sheet.contains('share-card-text'), false);
    });

    test('共有カード導線に「準備中」文言が残っていない', () {
      for (final p in [
        'lib/features/share_card/share_card_sheet.dart',
        'lib/features/share_card/widgets/share_card_content.dart',
      ]) {
        expect(read(p).contains('準備中'), false, reason: p);
      }
    });

    test('カードに英字種別ラベル・URL・QR が無い（ソース検査）', () {
      final c = read('lib/features/share_card/widgets/share_card_content.dart');
      expect(c.contains('OUTFIT'), false);
      expect(c.contains('http'), false);
      expect(c.toLowerCase().contains('qr'), false);
    });
  });
}
