import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/domain/services/cost_analysis_service.dart';
import 'package:flutter_test/flutter_test.dart';

WardrobeItem _item(
  String id, {
  required String category,
  int? price,
  int wear = 0,
  String? brand,
}) =>
    WardrobeItem(
      id: id,
      userId: 'u',
      itemName: id,
      mainCategory: category,
      brand: brand,
      purchasePrice: price,
      wearCount: wear,
    );

void main() {
  final svc = CostAnalysisService();

  test('総額・価格入力数・着用数の集計', () {
    final items = [
      _item('a', category: 'トップス', price: 5000, wear: 10),
      _item('b', category: 'ボトムス', price: 8000, wear: 0),
      _item('c', category: '靴', price: null, wear: 3),
    ];
    final r = svc.analyze(items);
    expect(r.totalSpent, 13000);
    expect(r.pricedCount, 2);
    expect(r.wornCount, 2); // a と c
    expect(r.byCategory['トップス'], 5000);
  });

  test('コスパが良いアイテムが先頭', () {
    final items = [
      _item('cheap', category: 'トップス', price: 1000, wear: 100), // 10/回
      _item('pricey', category: 'トップス', price: 50000, wear: 1), // 50000/回
    ];
    final r = svc.analyze(items);
    expect(r.bestValueItem?.id, 'cheap');
  });

  test('高額だが未着用を抽出', () {
    final items = [
      _item('coat', category: 'アウター', price: 30000, wear: 0),
      _item('tee', category: 'トップス', price: 2000, wear: 0),
    ];
    final r = svc.analyze(items);
    expect(r.expensiveUnworn.map((e) => e.id), contains('coat'));
    expect(r.expensiveUnworn.map((e) => e.id), isNot(contains('tee')));
  });

  test('ブランド別集計', () {
    final items = [
      _item('a', category: 'トップス', price: 3000, brand: 'X'),
      _item('b', category: 'ボトムス', price: 4000, brand: 'X'),
    ];
    final r = svc.analyze(items);
    expect(r.byBrand['X'], 7000);
  });
}
