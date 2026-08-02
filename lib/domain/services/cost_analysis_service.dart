import '../../data/models/wardrobe_item.dart';

/// 金額分析・コスパ分析の結果（§12）
class CostAnalysis {
  final int totalSpent; // 購入総額
  final int pricedCount; // 価格入力済み点数
  final int wornCount; // 着用済み点数
  final Map<String, int> byCategory; // カテゴリ別購入金額
  final Map<String, int> byBrand; // ブランド別購入金額
  final List<WardrobeItem> bestValue; // 1回あたり安い順
  final List<WardrobeItem> worstValue; // 1回あたり高い順
  final List<WardrobeItem> expensiveUnworn; // 高額だが未着用

  const CostAnalysis({
    this.totalSpent = 0,
    this.pricedCount = 0,
    this.wornCount = 0,
    this.byCategory = const {},
    this.byBrand = const {},
    this.bestValue = const [],
    this.worstValue = const [],
    this.expensiveUnworn = const [],
  });

  WardrobeItem? get bestValueItem => bestValue.isEmpty ? null : bestValue.first;
}

/// クローゼットの金額・コスパを集計するサービス
class CostAnalysisService {
  /// 高額の閾値（円）。未着用の高額アイテム抽出に使う。
  static const int expensiveThreshold = 10000;

  CostAnalysis analyze(List<WardrobeItem> items) {
    var totalSpent = 0;
    var pricedCount = 0;
    var wornCount = 0;
    final byCategory = <String, int>{};
    final byBrand = <String, int>{};
    final priced = <WardrobeItem>[];
    final expensiveUnworn = <WardrobeItem>[];

    for (final it in items) {
      if (it.wearCount > 0) wornCount++;
      final price = it.purchasePrice;
      if (price != null) {
        pricedCount++;
        totalSpent += price;
        byCategory[it.mainCategory] =
            (byCategory[it.mainCategory] ?? 0) + price;
        if (it.brand != null && it.brand!.isNotEmpty) {
          byBrand[it.brand!] = (byBrand[it.brand!] ?? 0) + price;
        }
        priced.add(it);
        if (price >= expensiveThreshold && it.wearCount == 0) {
          expensiveUnworn.add(it);
        }
      }
    }

    final withCpw = priced.where((i) => i.costPerWear != null).toList();
    final best = [...withCpw]
      ..sort((a, b) => a.costPerWear!.compareTo(b.costPerWear!));
    final worst = [...withCpw]
      ..sort((a, b) => b.costPerWear!.compareTo(a.costPerWear!));

    return CostAnalysis(
      totalSpent: totalSpent,
      pricedCount: pricedCount,
      wornCount: wornCount,
      byCategory: byCategory,
      byBrand: byBrand,
      bestValue: best.take(5).toList(),
      worstValue: worst.take(5).toList(),
      expensiveUnworn: expensiveUnworn
        ..sort(
            (a, b) => (b.purchasePrice ?? 0).compareTo(a.purchasePrice ?? 0)),
    );
  }
}
