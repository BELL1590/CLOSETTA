import '../../core/constants/category_constants.dart';
import '../../data/models/wardrobe_item.dart';

/// 簡易クローゼット診断（ローカル集計・§11）
class SimpleClosetDiagnosis {
  final int itemCount;
  final int accessoryCount;
  final int unwornCount;
  final List<({String category, int count})> topCategories;
  final List<({String color, int count})> topColors;

  const SimpleClosetDiagnosis({
    this.itemCount = 0,
    this.accessoryCount = 0,
    this.unwornCount = 0,
    this.topCategories = const [],
    this.topColors = const [],
  });
}

/// 色バランス分析（パーソナルカラー診断ではない・§11.3）
class ColorBalance {
  final List<({String color, int count})> manyColors; // 多い色
  final List<String> fewColors; // 少ない/眠っている色
  final List<({String color, int count})> recentlyWorn; // 最近着ている色
  final String? overspendColor; // 買いすぎ注意カラー
  final String comment;

  const ColorBalance({
    this.manyColors = const [],
    this.fewColors = const [],
    this.recentlyWorn = const [],
    this.overspendColor,
    this.comment = '',
  });
}

class ClosetDiagnosisService {
  SimpleClosetDiagnosis simple(List<WardrobeItem> items) {
    final colorCount = <String, int>{};
    final catCount = <String, int>{};
    var unworn = 0;
    var accessories = 0;
    for (final it in items) {
      if (it.color != null) {
        colorCount[it.color!] = (colorCount[it.color!] ?? 0) + 1;
      }
      catCount[it.mainCategory] = (catCount[it.mainCategory] ?? 0) + 1;
      if (it.wearCount == 0) unworn++;
      if (CategoryConstants.accessoryCategories.contains(it.mainCategory)) {
        accessories++;
      }
    }
    return SimpleClosetDiagnosis(
      itemCount: items.length,
      accessoryCount: accessories,
      unwornCount: unworn,
      topCategories: _topCat(catCount),
      topColors: _topColor(colorCount),
    );
  }

  ColorBalance colorBalance(List<WardrobeItem> items) {
    final colorCount = <String, int>{};
    final recentCount = <String, int>{};
    final threshold = DateTime.now().subtract(const Duration(days: 30));
    for (final it in items) {
      final c = it.color;
      if (c == null) continue;
      colorCount[c] = (colorCount[c] ?? 0) + 1;
      final last = it.lastWornDate;
      if (it.wearCount > 0 && last != null && last.isAfter(threshold)) {
        recentCount[c] = (recentCount[c] ?? 0) + 1;
      }
    }
    final many = _topColor(colorCount);
    final few = colorCount.entries
        .where((e) => e.value <= 1)
        .map((e) => e.key)
        .toList();
    // 買いすぎ注意：最も多い色が全体の40%以上
    String? overspend;
    if (many.isNotEmpty && items.isNotEmpty) {
      if (many.first.count / items.length >= 0.4) overspend = many.first.color;
    }
    final comment = many.isEmpty
        ? '色情報の登録が少なめです。色を登録すると分析が充実します。'
        : '登録服では${many.take(3).map((c) => c.color).join("・")}が多い傾向です。'
            '${few.isNotEmpty ? "${few.take(2).join("・")}は少なめなので、足すと着回しに変化が出しやすそうです。" : ""}';
    return ColorBalance(
      manyColors: many,
      fewColors: few,
      recentlyWorn: _topColor(recentCount),
      overspendColor: overspend,
      comment: comment,
    );
  }

  List<({String category, int count})> _topCat(Map<String, int> m) =>
      (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .take(5)
          .map((e) => (category: e.key, count: e.value))
          .toList();

  List<({String color, int count})> _topColor(Map<String, int> m) =>
      (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .take(5)
          .map((e) => (color: e.key, count: e.value))
          .toList();
}
