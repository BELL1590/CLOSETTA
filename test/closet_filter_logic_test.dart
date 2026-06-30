import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/closet_filter_logic.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.19：検索・フィルター・並び替えの純粋ロジック。
WardrobeItem _it(
  String id,
  String name, {
  String main = 'トップス',
  String? sub,
  String? color,
  String? brand,
  String? memo,
  List<String> season = const [],
  List<String> scene = const [],
  int wear = 0,
}) {
  return WardrobeItem(
    id: id,
    userId: 'u',
    itemName: name,
    mainCategory: main,
    subCategory: sub,
    color: color,
    brand: brand,
    memo: memo,
    season: season,
    scene: scene,
    wearCount: wear,
  );
}

void main() {
  // 取得順（新しい順）を想定して新しい→古い順に並べる
  final items = [
    _it('1', '白ブラウス',
        main: 'トップス', sub: 'ブラウス', color: '白', brand: 'ユニクロ', wear: 5),
    _it('2', '黒パンツ',
        main: 'ボトムス', sub: 'パンツ', color: '黒', season: ['春'], wear: 0),
    _it('3', '赤ニット',
        main: 'トップス', sub: 'ニット', color: '赤', memo: 'お気に入り', wear: 2),
    _it('4', '白スニーカー',
        main: '靴', sub: 'スニーカー', color: '白', season: ['夏'], wear: 10),
  ];

  group('検索', () {
    test('空クエリは全件', () {
      expect(applyClosetFilters(items: items, query: ''), hasLength(4));
      expect(applyClosetFilters(items: items, query: '   '), hasLength(4));
    });

    test('アイテム名で検索', () {
      final r = applyClosetFilters(items: items, query: 'ブラウス');
      expect(r.map((e) => e.id), ['1']);
    });

    test('色で検索（大文字小文字無視・部分一致）', () {
      final r = applyClosetFilters(items: items, query: '白');
      expect(r.map((e) => e.id), containsAll(['1', '4']));
      expect(r, hasLength(2));
    });

    test('ブランドで検索', () {
      final r = applyClosetFilters(items: items, query: 'ユニクロ');
      expect(r.map((e) => e.id), ['1']);
    });

    test('サブカテゴリで検索', () {
      final r = applyClosetFilters(items: items, query: 'スニーカー');
      expect(r.map((e) => e.id), ['4']);
    });

    test('メモで検索', () {
      final r = applyClosetFilters(items: items, query: 'お気に入り');
      expect(r.map((e) => e.id), ['3']);
    });

    test('大カテゴリで検索', () {
      final r = applyClosetFilters(items: items, query: 'ボトムス');
      expect(r.map((e) => e.id), ['2']);
    });
  });

  group('フィルター', () {
    test('カテゴリなし（null）は全件', () {
      expect(applyClosetFilters(items: items, category: null), hasLength(4));
    });

    test('カテゴリで絞り込み', () {
      final r = applyClosetFilters(items: items, category: 'トップス');
      expect(r.map((e) => e.id), containsAll(['1', '3']));
      expect(r, hasLength(2));
    });

    test('サブカテゴリで絞り込み', () {
      final r = applyClosetFilters(
          items: items, category: 'トップス', subcategory: 'ニット');
      expect(r.map((e) => e.id), ['3']);
    });

    test('シーズンで絞り込み（未設定は除外）', () {
      final r = applyClosetFilters(items: items, season: '春');
      expect(r.map((e) => e.id), ['2']);
    });

    test('シーズン「すべて」は未設定も含む全件', () {
      final r = applyClosetFilters(items: items, season: kClosetSeasonAll);
      expect(r, hasLength(4));
    });
  });

  group('並び替え', () {
    test('新しい順は取得順のまま', () {
      final r = applyClosetFilters(items: items, sort: ClosetSort.newest);
      expect(r.map((e) => e.id), ['1', '2', '3', '4']);
    });

    test('古い順は逆順', () {
      final r = applyClosetFilters(items: items, sort: ClosetSort.oldest);
      expect(r.map((e) => e.id), ['4', '3', '2', '1']);
    });

    test('名前順', () {
      final r = applyClosetFilters(items: items, sort: ClosetSort.name);
      final names = r.map((e) => e.itemName).toList();
      final sorted = [...names]..sort();
      expect(names, sorted);
    });

    test('未着用優先（未着用が先頭・各グループ内は元順）', () {
      final r = applyClosetFilters(items: items, sort: ClosetSort.unworn);
      expect(r.first.id, '2'); // wear=0
      // 未着用は先頭、残りは元の順
      expect(r.map((e) => e.id), ['2', '1', '3', '4']);
    });
  });

  test('検索 + カテゴリ + 並び替えの複合', () {
    final r = applyClosetFilters(
      items: items,
      query: '白',
      category: 'トップス',
      sort: ClosetSort.newest,
    );
    expect(r.map((e) => e.id), ['1']);
  });
}
