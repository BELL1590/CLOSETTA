import '../../shared/data/wardrobe_taxonomy.dart';

/// カテゴリ関連の定数。
/// 大カテゴリ・サブカテゴリ候補は WardrobeTaxonomy（Phase 5.19）を単一の出典とする。
class CategoryConstants {
  // メインカテゴリ（ClosetScreen タブ / ItemForm）
  static List<String> get mainCategories => WardrobeTaxonomy.categoryValues;

  // クローゼットのフィルタタブ（先頭に「すべて」）
  static List<String> get filterTabs => ['すべて', ...mainCategories];

  // 「小物」として集計するカテゴリ（Home の小物数・仕様 §19.1）
  // 靴・バッグ・小物・雨具・防寒具を小物系として数える。
  static const List<String> accessoryCategories = [
    '靴',
    'バッグ',
    '小物',
    '雨具',
    '防寒具',
  ];

  // カテゴリ別のサブカテゴリ候補（選択式・WardrobeTaxonomy 由来）
  static Map<String, List<String>> get subCategories =>
      WardrobeTaxonomy.subcategoryMap;
}
