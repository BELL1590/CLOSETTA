import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/features/purchase_memo/purchase_memo_filter_logic.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.23：検索・フィルター・並び替えの純粋ロジック。
PurchaseMemo _m(
  String id,
  String name, {
  String? category,
  String? sub,
  String? brand,
  String? memo,
  String status = 'considering',
  String? priority,
  int? price,
  int checks = 0,
}) {
  final check = <String, bool>{};
  for (var i = 0; i < checks; i++) {
    check[PrePurchaseCheck.items[i].$1] = true;
  }
  return PurchaseMemo(
    id: id,
    userId: 'u',
    itemName: name,
    category: category,
    subCategory: sub,
    brand: brand,
    memo: memo,
    status: status,
    priority: priority,
    expectedPrice: price,
    prePurchaseCheck: check,
  );
}

void main() {
  // 新しい→古い（取得順）
  final items = [
    _m('1', '白ブラウス',
        category: 'トップス',
        sub: 'ブラウス',
        brand: 'ユニクロ',
        priority: 'high',
        price: 5000,
        checks: 5),
    _m('2', '黒パンツ',
        category: 'ボトムス',
        sub: 'パンツ',
        status: 'hold',
        priority: 'low',
        price: 9000,
        checks: 3),
    _m('3', '赤ニット',
        category: 'トップス',
        sub: 'ニット',
        memo: 'お気に入り',
        status: 'purchased',
        price: 3000,
        checks: 1),
    _m('4', '黒ローファー',
        category: '靴', sub: 'ローファー', status: 'considering', checks: 0),
  ];

  group('検索', () {
    test('空クエリは全件', () {
      expect(applyMemoFilters(items: items, query: ''), hasLength(4));
    });
    test('アイテム名', () {
      expect(applyMemoFilters(items: items, query: 'ブラウス').map((e) => e.id),
          ['1']);
    });
    test('ブランド', () {
      expect(applyMemoFilters(items: items, query: 'ユニクロ').map((e) => e.id),
          ['1']);
    });
    test('カテゴリ', () {
      expect(
          applyMemoFilters(items: items, query: '靴').map((e) => e.id), ['4']);
    });
    test('サブカテゴリ', () {
      expect(
          applyMemoFilters(items: items, query: 'ニット').map((e) => e.id), ['3']);
    });
    test('メモ本文', () {
      expect(applyMemoFilters(items: items, query: 'お気に入り').map((e) => e.id),
          ['3']);
    });
  });

  group('フィルター', () {
    test('ステータス', () {
      expect(applyMemoFilters(items: items, status: 'hold').map((e) => e.id),
          ['2']);
    });
    test('カテゴリ', () {
      expect(applyMemoFilters(items: items, category: 'トップス').map((e) => e.id),
          containsAll(['1', '3']));
    });
    test('サブカテゴリ', () {
      expect(
          applyMemoFilters(items: items, category: 'トップス', subcategory: 'ニット')
              .map((e) => e.id),
          ['3']);
    });
    test('優先度（high）', () {
      expect(applyMemoFilters(items: items, priority: 'high').map((e) => e.id),
          ['1']);
    });
    test('優先度（未設定）', () {
      final r = applyMemoFilters(items: items, priority: kMemoPriorityUnset);
      // priority 未設定は id3, id4
      expect(r.map((e) => e.id), containsAll(['3', '4']));
      expect(r, hasLength(2));
    });
    test('チェック進捗（良い買い物かも = 4〜5）', () {
      expect(
          applyMemoFilters(items: items, check: PurchaseMemoCheckFilter.good)
              .map((e) => e.id),
          ['1']);
    });
    test('チェック進捗（未チェック = 0）', () {
      expect(
          applyMemoFilters(
                  items: items, check: PurchaseMemoCheckFilter.unchecked)
              .map((e) => e.id),
          ['4']);
    });
    test('checkBucketOf の境界', () {
      expect(checkBucketOf(5), PurchaseMemoCheckFilter.good);
      expect(checkBucketOf(4), PurchaseMemoCheckFilter.good);
      expect(checkBucketOf(3), PurchaseMemoCheckFilter.consider);
      expect(checkBucketOf(2), PurchaseMemoCheckFilter.skip);
      expect(checkBucketOf(1), PurchaseMemoCheckFilter.skip);
      expect(checkBucketOf(0), PurchaseMemoCheckFilter.unchecked);
    });
  });

  group('並び替え', () {
    test('新しい順は取得順', () {
      expect(
          applyMemoFilters(items: items, sort: PurchaseMemoSort.newest)
              .map((e) => e.id),
          ['1', '2', '3', '4']);
    });
    test('古い順は逆順', () {
      expect(
          applyMemoFilters(items: items, sort: PurchaseMemoSort.oldest)
              .map((e) => e.id),
          ['4', '3', '2', '1']);
    });
    test('名前順', () {
      final r = applyMemoFilters(items: items, sort: PurchaseMemoSort.name);
      final names = r.map((e) => e.itemName).toList();
      final sorted = [...names]..sort();
      expect(names, sorted);
    });
    test('価格が高い順（未設定は末尾）', () {
      final r =
          applyMemoFilters(items: items, sort: PurchaseMemoSort.priceHigh);
      expect(r.map((e) => e.id), ['2', '1', '3', '4']); // 9000,5000,3000,null
      expect(r.last.id, '4'); // 価格未設定は末尾
    });
    test('価格が安い順（未設定は末尾）', () {
      final r = applyMemoFilters(items: items, sort: PurchaseMemoSort.priceLow);
      expect(r.map((e) => e.id), ['3', '1', '2', '4']); // 3000,5000,9000,null
      expect(r.last.id, '4');
    });
    test('優先度が高い順（未設定は末尾）', () {
      final r =
          applyMemoFilters(items: items, sort: PurchaseMemoSort.priorityHigh);
      expect(r.first.id, '1'); // high
      expect(r[1].id, '2'); // low はその次（mid なし）
      // id3,id4 は未設定 → 末尾
      expect(r.sublist(2).map((e) => e.id), containsAll(['3', '4']));
    });
  });

  test('検索 + フィルター + 並び替えの複合', () {
    final r = applyMemoFilters(
      items: items,
      category: 'トップス',
      sort: PurchaseMemoSort.priceLow,
    );
    expect(r.map((e) => e.id), ['3', '1']); // 3000, 5000
  });
}
