/// クローゼットの大カテゴリ・サブカテゴリのマスタ（Phase 5.19）。
///
/// サブカテゴリを「選択式」にするための候補定義。
/// 既存DBは日本語のカテゴリ値で保存されているため、内部 value も日本語（= label）に
/// 揃えて互換性を保つ（既存DB構造は変更しない）。
/// 将来 't_shirt' のような安定値へ移行する場合に備え、value / label を分離している。
class WardrobeSubcategoryOption {
  final String value;
  final String label;
  const WardrobeSubcategoryOption({required this.value, required this.label});
}

class WardrobeCategoryOption {
  final String value;
  final String label;
  final List<WardrobeSubcategoryOption> subcategories;
  const WardrobeCategoryOption({
    required this.value,
    required this.label,
    this.subcategories = const [],
  });
}

class WardrobeTaxonomy {
  const WardrobeTaxonomy._();

  /// 大カテゴリ → サブカテゴリ候補。
  /// トップス〜小物は Phase 5.19 指示書のリスト。
  /// 雨具・防寒具は既存データ互換のため残し、その他はフォールバック用。
  static const List<WardrobeCategoryOption> categories = [
    WardrobeCategoryOption(
      value: 'トップス',
      label: 'トップス',
      subcategories: [
        WardrobeSubcategoryOption(value: 'Tシャツ', label: 'Tシャツ'),
        WardrobeSubcategoryOption(value: 'カットソー', label: 'カットソー'),
        WardrobeSubcategoryOption(value: 'シャツ', label: 'シャツ'),
        WardrobeSubcategoryOption(value: 'ブラウス', label: 'ブラウス'),
        WardrobeSubcategoryOption(value: 'ニット', label: 'ニット'),
        WardrobeSubcategoryOption(value: 'カーディガン', label: 'カーディガン'),
        WardrobeSubcategoryOption(value: 'スウェット', label: 'スウェット'),
        WardrobeSubcategoryOption(value: 'パーカー', label: 'パーカー'),
        WardrobeSubcategoryOption(value: 'キャミソール', label: 'キャミソール'),
        WardrobeSubcategoryOption(value: 'タンクトップ', label: 'タンクトップ'),
        WardrobeSubcategoryOption(value: 'ベスト', label: 'ベスト'),
        WardrobeSubcategoryOption(value: 'その他トップス', label: 'その他トップス'),
      ],
    ),
    WardrobeCategoryOption(
      value: 'ボトムス',
      label: 'ボトムス',
      subcategories: [
        WardrobeSubcategoryOption(value: 'デニム', label: 'デニム'),
        WardrobeSubcategoryOption(value: 'パンツ', label: 'パンツ'),
        WardrobeSubcategoryOption(value: 'スラックス', label: 'スラックス'),
        WardrobeSubcategoryOption(value: 'ショートパンツ', label: 'ショートパンツ'),
        WardrobeSubcategoryOption(value: 'スカート', label: 'スカート'),
        WardrobeSubcategoryOption(value: 'ロングスカート', label: 'ロングスカート'),
        WardrobeSubcategoryOption(value: 'レギンス', label: 'レギンス'),
        WardrobeSubcategoryOption(value: 'その他ボトムス', label: 'その他ボトムス'),
      ],
    ),
    WardrobeCategoryOption(
      value: 'ワンピース',
      label: 'ワンピース',
      subcategories: [
        WardrobeSubcategoryOption(value: 'ワンピース', label: 'ワンピース'),
        WardrobeSubcategoryOption(value: 'シャツワンピース', label: 'シャツワンピース'),
        WardrobeSubcategoryOption(value: 'ニットワンピース', label: 'ニットワンピース'),
        WardrobeSubcategoryOption(value: 'キャミワンピース', label: 'キャミワンピース'),
        WardrobeSubcategoryOption(value: 'ジャンパースカート', label: 'ジャンパースカート'),
        WardrobeSubcategoryOption(value: 'ドレス', label: 'ドレス'),
        WardrobeSubcategoryOption(value: 'その他ワンピース', label: 'その他ワンピース'),
      ],
    ),
    WardrobeCategoryOption(
      value: 'アウター',
      label: 'アウター',
      subcategories: [
        WardrobeSubcategoryOption(value: 'ジャケット', label: 'ジャケット'),
        WardrobeSubcategoryOption(value: 'コート', label: 'コート'),
        WardrobeSubcategoryOption(value: 'トレンチコート', label: 'トレンチコート'),
        WardrobeSubcategoryOption(value: 'ダウン', label: 'ダウン'),
        WardrobeSubcategoryOption(value: 'ブルゾン', label: 'ブルゾン'),
        WardrobeSubcategoryOption(value: 'カーディガン', label: 'カーディガン'),
        WardrobeSubcategoryOption(value: 'ジレ', label: 'ジレ'),
        WardrobeSubcategoryOption(value: 'その他アウター', label: 'その他アウター'),
      ],
    ),
    WardrobeCategoryOption(
      value: '靴',
      label: '靴',
      subcategories: [
        WardrobeSubcategoryOption(value: 'スニーカー', label: 'スニーカー'),
        WardrobeSubcategoryOption(value: 'パンプス', label: 'パンプス'),
        WardrobeSubcategoryOption(value: 'サンダル', label: 'サンダル'),
        WardrobeSubcategoryOption(value: 'ブーツ', label: 'ブーツ'),
        WardrobeSubcategoryOption(value: 'ローファー', label: 'ローファー'),
        WardrobeSubcategoryOption(value: 'フラットシューズ', label: 'フラットシューズ'),
        WardrobeSubcategoryOption(value: 'ヒール', label: 'ヒール'),
        WardrobeSubcategoryOption(value: 'その他シューズ', label: 'その他シューズ'),
      ],
    ),
    WardrobeCategoryOption(
      value: 'バッグ',
      label: 'バッグ',
      subcategories: [
        WardrobeSubcategoryOption(value: 'ハンドバッグ', label: 'ハンドバッグ'),
        WardrobeSubcategoryOption(value: 'ショルダーバッグ', label: 'ショルダーバッグ'),
        WardrobeSubcategoryOption(value: 'トートバッグ', label: 'トートバッグ'),
        WardrobeSubcategoryOption(value: 'リュック', label: 'リュック'),
        WardrobeSubcategoryOption(value: 'クラッチバッグ', label: 'クラッチバッグ'),
        WardrobeSubcategoryOption(value: 'ミニバッグ', label: 'ミニバッグ'),
        WardrobeSubcategoryOption(value: 'その他バッグ', label: 'その他バッグ'),
      ],
    ),
    WardrobeCategoryOption(
      value: '小物',
      label: '小物',
      subcategories: [
        WardrobeSubcategoryOption(value: '帽子', label: '帽子'),
        WardrobeSubcategoryOption(value: 'マフラー', label: 'マフラー'),
        WardrobeSubcategoryOption(value: 'ストール', label: 'ストール'),
        WardrobeSubcategoryOption(value: 'ベルト', label: 'ベルト'),
        WardrobeSubcategoryOption(value: '財布', label: '財布'),
        WardrobeSubcategoryOption(value: '時計', label: '時計'),
        WardrobeSubcategoryOption(value: 'メガネ', label: 'メガネ'),
        WardrobeSubcategoryOption(value: 'サングラス', label: 'サングラス'),
        WardrobeSubcategoryOption(value: 'アクセサリー', label: 'アクセサリー'),
        WardrobeSubcategoryOption(value: 'ヘアアクセサリー', label: 'ヘアアクセサリー'),
        WardrobeSubcategoryOption(value: 'その他小物', label: 'その他小物'),
      ],
    ),
    // --- 以下は既存データ互換のため残す（指示書の主要カテゴリには含まれない） ---
    WardrobeCategoryOption(
      value: '雨具',
      label: '雨具',
      subcategories: [
        WardrobeSubcategoryOption(value: '折りたたみ傘', label: '折りたたみ傘'),
        WardrobeSubcategoryOption(value: 'レインコート', label: 'レインコート'),
        WardrobeSubcategoryOption(value: 'レインシューズ', label: 'レインシューズ'),
        WardrobeSubcategoryOption(value: 'その他雨具', label: 'その他雨具'),
      ],
    ),
    WardrobeCategoryOption(
      value: '防寒具',
      label: '防寒具',
      subcategories: [
        WardrobeSubcategoryOption(value: 'マフラー', label: 'マフラー'),
        WardrobeSubcategoryOption(value: '手袋', label: '手袋'),
        WardrobeSubcategoryOption(value: 'ニット帽', label: 'ニット帽'),
        WardrobeSubcategoryOption(value: 'ヒートインナー', label: 'ヒートインナー'),
        WardrobeSubcategoryOption(value: 'その他防寒具', label: 'その他防寒具'),
      ],
    ),
    WardrobeCategoryOption(
      value: 'その他',
      label: 'その他',
      subcategories: [
        WardrobeSubcategoryOption(value: 'その他', label: 'その他'),
      ],
    ),
  ];

  /// 大カテゴリの value 一覧（= DB 保存値）。
  static List<String> get categoryValues =>
      categories.map((c) => c.value).toList();

  /// 大カテゴリの表示ラベル一覧。
  static List<String> get categoryLabels =>
      categories.map((c) => c.label).toList();

  /// 大カテゴリ → サブカテゴリ value のマップ。
  static Map<String, List<String>> get subcategoryMap => {
        for (final c in categories)
          c.value: c.subcategories.map((s) => s.value).toList(),
      };

  /// value から大カテゴリを引く（未知は null）。
  static WardrobeCategoryOption? categoryOf(String? value) {
    if (value == null) return null;
    for (final c in categories) {
      if (c.value == value) return c;
    }
    return null;
  }

  /// 指定カテゴリのサブカテゴリ候補（未知カテゴリは空）。
  static List<WardrobeSubcategoryOption> subcategoriesOf(
          String? categoryValue) =>
      categoryOf(categoryValue)?.subcategories ?? const [];

  /// 指定カテゴリのサブカテゴリ value 一覧。
  static List<String> subcategoryValuesOf(String? categoryValue) =>
      subcategoriesOf(categoryValue).map((s) => s.value).toList();

  /// その value がカテゴリ配下の既知サブカテゴリかどうか。
  static bool isKnownSubcategory(String? categoryValue, String? subValue) {
    if (subValue == null || subValue.isEmpty) return false;
    return subcategoriesOf(categoryValue).any((s) => s.value == subValue);
  }

  /// 表示用ラベル。未設定は「未設定」、未知の値はそのまま返す。
  static String displaySubcategory(String? categoryValue, String? subValue) {
    if (subValue == null || subValue.isEmpty) return '未設定';
    for (final s in subcategoriesOf(categoryValue)) {
      if (s.value == subValue) return s.label;
    }
    return subValue;
  }
}
