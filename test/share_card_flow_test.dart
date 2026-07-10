import 'dart:io';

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
      expect(p.dateLabel, '2026年7月10日');
      expect(p.itemNames, ['A', 'B']);
      expect(p.trendTags, ['リネン', 'シアー素材', 'ワイドパンツ']);
      expect(p.memo, 'ランチ');
    });

    test('displayTrendTags は最大3件・空なら空', () {
      expect(
        ShareCardPayload.fromItem(_item(
                trend: const ['t1', 't2', 't3', 't4', 't5']))
            .displayTrendTags,
        ['t1', 't2', 't3'],
      );
      expect(ShareCardPayload.fromItem(_item()).displayTrendTags, isEmpty);
    });
  });

  group('ShareCardContent', () {
    testWidgets('trend_tags があればトレンド行を表示する', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(
          type: ShareCardType.item,
          title: '白シャツ',
          subtitle: 'トップス / シャツ',
          trendTags: ['シアー素材', 'リネン'],
        ),
      )));
      expect(find.text('白シャツ'), findsOneWidget);
      expect(find.textContaining('トレンド:'), findsOneWidget);
      expect(find.textContaining('シアー素材'), findsOneWidget);
    });

    testWidgets('trend_tags が空ならトレンド行を表示しない', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(type: ShareCardType.item, title: 'バッグ'),
      )));
      expect(find.textContaining('トレンド:'), findsNothing);
    });

    testWidgets('trend_tags は4件以上でも3件までしか出さない', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(
          type: ShareCardType.item,
          title: 'X',
          trendTags: ['タグ1', 'タグ2', 'タグ3', 'タグ4'],
        ),
      )));
      expect(find.textContaining('タグ3'), findsOneWidget);
      expect(find.textContaining('タグ4'), findsNothing);
    });

    testWidgets('画像がなくてもカードを描画できる（クラッシュしない）', (tester) async {
      await tester.pumpWidget(_wrap(const ShareCardContent(
        payload: ShareCardPayload(type: ShareCardType.item, title: '画像なし'),
      )));
      expect(find.text('画像なし'), findsOneWidget);
      expect(find.byIcon(Icons.checkroom), findsOneWidget);
      expect(tester.takeException(), isNull);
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
      expect(read('lib/core/router/app_router.dart').contains('ShareCardScreen'),
          false);
    });

    test('Home クイックアクションから共有カードの generic 導線を撤去', () {
      final g = read('lib/features/home/widgets/quick_action_grid.dart');
      expect(g.contains('RouteNames.shareCard'), false);
      expect(g.contains('共有カード'), false);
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
      final render =
          read('lib/domain/services/share_card_render_service.dart');
      expect(render.contains('Share.shareXFiles'), true);
    });

    test('共有カード導線に「準備中」文言が残っていない', () {
      for (final p in [
        'lib/features/share_card/share_card_sheet.dart',
        'lib/features/share_card/widgets/share_card_content.dart',
      ]) {
        expect(read(p).contains('準備中'), false, reason: p);
      }
    });
  });
}
