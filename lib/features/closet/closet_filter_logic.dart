import '../../data/models/wardrobe_item.dart';

/// クローゼットの検索・フィルター・並び替えの純粋ロジック（Phase 5.19）。
/// UI から切り離し、単体テストしやすくしている（ローカルフィルターのみ）。

/// シーズンフィルターの「すべて」を表す値。
const String kClosetSeasonAll = 'すべて';

/// 並び替えの種類。
enum ClosetSort {
  newest('新しい順'),
  oldest('古い順'),
  name('名前順'),
  unworn('未着用優先');

  const ClosetSort(this.label);
  final String label;
}

/// 検索クエリにアイテムが一致するか。
/// 検索対象：アイテム名・大カテゴリ・サブカテゴリ・色・ブランド・メモ・シーズン・シーン。
/// 大文字小文字は区別しない。空クエリは常に一致。
bool closetMatchesQuery(WardrobeItem item, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final fields = <String?>[
    item.itemName,
    item.mainCategory,
    item.subCategory,
    item.color,
    item.brand,
    item.memo,
    ...item.season,
    ...item.scene,
  ];
  for (final f in fields) {
    if (f != null && f.toLowerCase().contains(q)) return true;
  }
  return false;
}

/// 検索・カテゴリ・サブカテゴリ・シーズンで絞り込み、指定順に並べ替える。
/// - category=null / subcategory=null は絞り込みなし。
/// - season=kClosetSeasonAll は絞り込みなし（未設定アイテムも残る）。
/// - 特定シーズン時は season を含むアイテムのみ（未設定は除外）。
List<WardrobeItem> applyClosetFilters({
  required List<WardrobeItem> items,
  String query = '',
  String? category,
  String? subcategory,
  String season = kClosetSeasonAll,
  ClosetSort sort = ClosetSort.newest,
}) {
  final filtered = items.where((it) {
    if (category != null && it.mainCategory != category) return false;
    if (subcategory != null && it.subCategory != subcategory) return false;
    if (season != kClosetSeasonAll && !it.season.contains(season)) return false;
    if (!closetMatchesQuery(it, query)) return false;
    return true;
  }).toList();
  return _sortCloset(filtered, sort);
}

List<WardrobeItem> _sortCloset(List<WardrobeItem> items, ClosetSort sort) {
  switch (sort) {
    case ClosetSort.newest:
      // 取得時点で created_at 降順（= 新しい順）。
      return List.of(items);
    case ClosetSort.oldest:
      return items.reversed.toList();
    case ClosetSort.name:
      final list = List.of(items)
        ..sort((a, b) => _nameKey(a).compareTo(_nameKey(b)));
      return list;
    case ClosetSort.unworn:
      // 未着用を先頭へ。各グループ内は元の順（新しい順）を維持。
      final unworn = items.where((i) => i.wearCount == 0).toList();
      final worn = items.where((i) => i.wearCount > 0).toList();
      return [...unworn, ...worn];
  }
}

String _nameKey(WardrobeItem i) =>
    (i.itemName == null || i.itemName!.isEmpty) ? i.mainCategory : i.itemName!;
