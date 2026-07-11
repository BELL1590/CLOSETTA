import 'wardrobe_item.dart';

/// 共有カードの種類（Phase 5.36）。
enum ShareCardType { item, wearLog, outfit }

/// 共有カード用にタイトルを短く整形する（AIは呼ばない・Hotfix グリッド型）。
/// 簡単な固定変換 → 記号除去 → 14文字超は「…」で切り詰める。
String compactShareTitle(String title) {
  final t = title.trim();
  if (t.isEmpty) return t;
  // 簡単な固定変換（過剰な自然言語処理はしない）
  if (t.contains('通勤') && (t.contains('真夏') || t.contains('涼'))) {
    return '涼やか通勤コーデ';
  }
  if (t.contains('デート')) return 'お出かけデートコーデ';
  if (t.contains('カフェ')) return 'カフェコーデ';
  if (t.contains('きれいめ')) return 'きれいめコーデ';
  final normalized = t
      .replaceAll(RegExp('[！!。]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final runes = normalized.runes.toList();
  if (runes.length <= 14) return normalized;
  return '${String.fromCharCodes(runes.take(14))}…';
}

/// 共有カード用アイテム名の短縮に使う代表パターン（後半に含まれれば自然名にする）。
const _shareCardNamePatterns = <String>[
  'ドローストリングバッグ',
  'ショルダーバッグ',
  'トートバッグ',
  'ハンドバッグ',
  'バックパック',
  'レインシューズ',
  'スニーカー',
  'サンダル',
  'パンプス',
  'ブーツ',
  'ローファー',
  'ワイドパンツ',
  'デニムパンツ',
  'スラックス',
  'Tシャツ',
  'ブラウス',
  'カットソー',
  'ニット',
  'シャツ',
  'ワンピース',
  'ジャケット',
  'カーディガン',
  'コート',
];

/// 共有カード表示専用のアイテム表示名を整形する（AIは呼ばない・DBは変更しない）。
/// 優先順位: 整形済み name → subCategory → category の自然名 → 「アイテム」。
String compactShareItemName({
  required String? name,
  required String? category,
  required String? subCategory,
}) {
  final cleanedName = (name ?? '').trim();
  if (cleanedName.isNotEmpty) {
    return _shortenLongItemName(cleanedName);
  }
  final cleanedSub = (subCategory ?? '').trim();
  if (cleanedSub.isNotEmpty) return cleanedSub;

  final cleanedCategory = (category ?? '').trim();
  return switch (cleanedCategory) {
    '靴' => 'シューズ',
    '' => 'アイテム',
    _ => cleanedCategory,
  };
}

/// 長い名前・ブランド前置きを、代表パターンの自然名に短縮する。
/// 短くて説明的な日本語名（例「ドットトップス」）はそのまま活かす。
String _shortenLongItemName(String value) {
  final runes = value.runes.toList();
  final hasLatin = RegExp('[A-Za-z]').hasMatch(value); // ブランド前置き想定
  final isLong = runes.length > 14;
  if (!hasLatin && !isLong) return value;
  // 長い/ブランド付きのときだけ、後半の代表パターンで自然な短名にする。
  for (final pattern in _shareCardNamePatterns) {
    if (value.contains(pattern)) return pattern;
  }
  if (runes.length > 18) {
    return '${String.fromCharCodes(runes.take(18))}…';
  }
  return value;
}

/// 共有カード表示専用のカテゴリ順位（Hotfix・見た目の自然さ優先）。
/// DB 保存順・クローゼット一覧・着用記録本体の表示順には影響しない。
/// taxonomy（wardrobe_taxonomy.dart）の実値に合わせている。
int shareCardCategoryRank(String? category) {
  switch (category) {
    case 'アウター':
      return 10;
    case 'トップス':
      return 20;
    case 'ワンピース':
      return 30;
    case 'ボトムス':
      return 40;
    case '靴':
      return 50;
    case 'バッグ':
      return 60;
    case '小物':
      return 70;
    case '雨具':
      return 72;
    case '防寒具':
      return 74;
    case 'その他':
      return 80;
    default:
      return 999; // 未知カテゴリは最後
  }
}

/// 共有カードの画像グリッド/アイテム名一覧用にカテゴリ順へ並べ替える。
/// 同カテゴリ内は元の順番を維持（stable）。元リストは変更しない。
List<WardrobeItem> sortShareCardItemsForGrid(List<WardrobeItem> items) {
  final indexed = [
    for (var i = 0; i < items.length; i++) (index: i, item: items[i]),
  ];
  indexed.sort((a, b) {
    final aRank = shareCardCategoryRank(a.item.mainCategory);
    final bRank = shareCardCategoryRank(b.item.mainCategory);
    if (aRank != bRank) return aRank.compareTo(bRank);
    return a.index.compareTo(b.index);
  });
  return [for (final e in indexed) e.item];
}

/// 共有カードの表示内容を統一して持つ Payload（Phase 5.36）。
///
/// アイテム詳細 / 着用記録 / コーデ から生成し、`ShareCardContent` が描画する。
/// AI は呼ばず、DB に保存済みの実データ（trend_tags 含む）のみを使う。
class ShareCardPayload {
  const ShareCardPayload({
    required this.type,
    required this.title,
    this.subtitle,
    this.item,
    this.items = const [],
    this.category,
    this.subCategory,
    this.colors = const [],
    this.seasons = const [],
    this.scenes = const [],
    this.trendTags = const [],
    this.itemNames = const [],
    this.dateLabel,
    this.weatherLabel,
    this.memo,
  });

  final ShareCardType type;
  final String title;
  final String? subtitle;

  /// カード画像に使う代表アイテム（null なら placeholder）。
  final WardrobeItem? item;

  /// グリッド表示用の全アイテム（コーデ/着用記録。表示は最大4件）。
  final List<WardrobeItem> items;
  final String? category;
  final String? subCategory;
  final List<String> colors;
  final List<String> seasons;
  final List<String> scenes;

  /// トレンドタグ（DB 保存済みのみ・共有時に AI 生成しない）。
  final List<String> trendTags;
  final List<String> itemNames;
  final String? dateLabel;
  final String? weatherLabel;
  final String? memo;

  /// カードに表示する trend_tags（最大3件・空なら呼び出し側で行ごと非表示）。
  List<String> get displayTrendTags =>
      trendTags.where((t) => t.trim().isNotEmpty).take(3).toList();

  /// 画像グリッドに使うアイテム（最大4件。アイテム単体カードは代表1件）。
  List<WardrobeItem> get gridItems {
    if (items.isNotEmpty) {
      if (type == ShareCardType.item) return [items.first];
      return items.take(4).toList();
    }
    return item != null ? [item!] : const [];
  }

  /// 代表アイテムの Storage パス（詳細画像優先→サムネイル）。署名付きURL解決に使う。
  String? get imageStoragePath {
    final it = item;
    if (it == null) return null;
    final p = it.imageStoragePath;
    if (p != null && p.isNotEmpty) return p;
    final t = it.thumbnailStoragePath;
    if (t != null && t.isNotEmpty) return t;
    return null;
  }

  /// 旧来のネットワーク画像 URL（あれば）。
  String? get imageUrl =>
      (item?.imageUrl != null && item!.imageUrl!.isNotEmpty)
          ? item!.imageUrl
          : null;

  /// 端末ローカル画像パス（登録直後プレビュー等）。
  String? get imageLocalPath =>
      (item?.imageLocalPath != null && item!.imageLocalPath!.isNotEmpty)
          ? item!.imageLocalPath
          : null;

  /// アイテム詳細の共有カード。
  factory ShareCardPayload.fromItem(WardrobeItem item) {
    final name = (item.itemName != null && item.itemName!.trim().isNotEmpty)
        ? item.itemName!.trim()
        : item.mainCategory;
    final hasSub = item.subCategory != null && item.subCategory!.trim().isNotEmpty;
    return ShareCardPayload(
      type: ShareCardType.item,
      title: name,
      subtitle: hasSub
          ? '${item.mainCategory} / ${item.subCategory}'
          : item.mainCategory,
      item: item,
      items: [item],
      category: item.mainCategory,
      subCategory: hasSub ? item.subCategory : null,
      colors: (item.color != null && item.color!.trim().isNotEmpty)
          ? [item.color!.trim()]
          : const [],
      seasons: item.season,
      scenes: item.scene,
      trendTags: item.trendTags,
    );
  }

  /// 着用記録の共有カード。
  factory ShareCardPayload.fromWearLog({
    required String dateLabel,
    required List<WardrobeItem> items,
    String? memo,
    String? weatherLabel,
  }) =>
      ShareCardPayload._fromItems(
        type: ShareCardType.wearLog,
        // タイトルは固定（日付は dateLabel として別行に出す）
        title: '今日のコーデ記録',
        items: items,
        dateLabel: dateLabel,
        memo: memo,
        weatherLabel: weatherLabel,
      );

  /// コーデの共有カード（AIコーデ / コーデ詳細）。
  factory ShareCardPayload.fromOutfit({
    required String title,
    required List<WardrobeItem> items,
    String? weatherLabel,
  }) =>
      ShareCardPayload._fromItems(
        type: ShareCardType.outfit,
        // 長いAIタイトルは短く整形（AIは呼ばない・§7.1）
        title: compactShareTitle(title),
        items: items,
        weatherLabel: weatherLabel,
      );

  /// 複数アイテムから代表画像・アイテム名一覧・trend_tags を集約する。
  factory ShareCardPayload._fromItems({
    required ShareCardType type,
    required String title,
    required List<WardrobeItem> items,
    String? dateLabel,
    String? memo,
    String? weatherLabel,
  }) {
    // 共有カード表示専用のカテゴリ順（元リスト・保存順は変更しない）。
    final sorted = sortShareCardItemsForGrid(items);

    bool hasImage(WardrobeItem i) =>
        (i.imageStoragePath != null && i.imageStoragePath!.isNotEmpty) ||
        (i.thumbnailStoragePath != null && i.thumbnailStoragePath!.isNotEmpty) ||
        (i.imageUrl != null && i.imageUrl!.isNotEmpty) ||
        (i.imageLocalPath != null && i.imageLocalPath!.isNotEmpty);

    WardrobeItem? primary;
    for (final i in sorted) {
      if (hasImage(i)) {
        primary = i;
        break;
      }
    }
    primary ??= sorted.isNotEmpty ? sorted.first : null;

    // trend_tags は全アイテム横断で重複排除（カテゴリ順に沿った順）。
    final tags = <String>[];
    for (final i in sorted) {
      for (final t in i.trendTags) {
        final v = t.trim();
        if (v.isNotEmpty && !tags.contains(v)) tags.add(v);
      }
    }

    return ShareCardPayload(
      type: type,
      title: title,
      item: primary,
      items: sorted,
      itemNames: sorted
          .map((i) => compactShareItemName(
                name: i.itemName,
                category: i.mainCategory,
                subCategory: i.subCategory,
              ))
          .toList(),
      trendTags: tags,
      dateLabel: dateLabel,
      memo: memo,
      weatherLabel: weatherLabel,
    );
  }
}
