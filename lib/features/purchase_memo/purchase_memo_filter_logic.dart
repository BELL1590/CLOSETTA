import '../../core/constants/plan_constants.dart';
import '../../data/models/purchase_memo.dart';

/// 購入予定メモの検索・フィルター・並び替えの純粋ロジック（Phase 5.23）。
/// UI から切り離し、単体テストしやすくしている（ローカルフィルターのみ）。

/// 各フィルターの「すべて」は null で表す。優先度の「未設定」だけ sentinel を使う。
const String kMemoPriorityUnset = '__unset__';

/// 並び替えの種類。
enum PurchaseMemoSort {
  newest('新しい順'),
  oldest('古い順'),
  name('名前順'),
  priceHigh('価格が高い順'),
  priceLow('価格が安い順'),
  priorityHigh('優先度が高い順'),
  checkHigh('チェックが多い順');

  const PurchaseMemoSort(this.label);
  final String label;
}

/// 買う前チェックの進捗フィルター。
enum PurchaseMemoCheckFilter {
  all('すべて'),
  good('良い買い物かも'),
  consider('少し考えてもよさそう'),
  skip('見送りでもいいかも'),
  unchecked('未チェック');

  const PurchaseMemoCheckFilter(this.label);
  final String label;
}

/// チェック達成数をフィルター区分に分類する。
/// 4〜5=良い / 3=少し考える / 1〜2=見送り / 0=未チェック。
PurchaseMemoCheckFilter checkBucketOf(int checked) {
  if (checked >= 4) return PurchaseMemoCheckFilter.good;
  if (checked == 3) return PurchaseMemoCheckFilter.consider;
  if (checked >= 1) return PurchaseMemoCheckFilter.skip;
  return PurchaseMemoCheckFilter.unchecked;
}

bool _isKnownPriority(String? p) =>
    p != null && PurchaseMemoPriority.labels.containsKey(p);

/// 検索クエリにメモが一致するか。
/// 対象：アイテム名・ブランド・カテゴリ・サブカテゴリ・ステータス・優先度・価格・
/// 商品URL・メモ・買う前チェックの判定文言。大文字小文字は区別しない。
bool memoMatchesQuery(PurchaseMemo m, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final fields = <String?>[
    m.itemName,
    m.brand,
    m.category,
    m.subCategory,
    PurchaseMemoStatus.labels[m.status],
    m.status,
    _isKnownPriority(m.priority)
        ? PurchaseMemoPriority.labels[m.priority]
        : null,
    m.expectedPrice?.toString(),
    m.productUrl,
    m.memo,
    PrePurchaseCheck.judgment(m.checkedCount),
  ];
  for (final f in fields) {
    if (f != null && f.toLowerCase().contains(q)) return true;
  }
  return false;
}

/// 検索・フィルターを適用し、指定順に並べ替える。
/// 各フィルターは null=すべて。priority は kMemoPriorityUnset で「未設定」を表す。
List<PurchaseMemo> applyMemoFilters({
  required List<PurchaseMemo> items,
  String query = '',
  String? status,
  String? category,
  String? subcategory,
  String? priority,
  PurchaseMemoCheckFilter check = PurchaseMemoCheckFilter.all,
  PurchaseMemoSort sort = PurchaseMemoSort.newest,
}) {
  final filtered = items.where((m) {
    if (status != null && m.status != status) return false;
    if (category != null && m.category != category) return false;
    if (subcategory != null && m.subCategory != subcategory) return false;
    if (priority != null) {
      if (priority == kMemoPriorityUnset) {
        if (_isKnownPriority(m.priority)) return false;
      } else if (m.priority != priority) {
        return false;
      }
    }
    if (check != PurchaseMemoCheckFilter.all &&
        checkBucketOf(m.checkedCount) != check) {
      return false;
    }
    if (!memoMatchesQuery(m, query)) return false;
    return true;
  }).toList();
  return _sortMemos(filtered, sort);
}

int _priorityRank(PurchaseMemo m) {
  switch (m.priority) {
    case 'high':
      return 0;
    case 'mid':
      return 1;
    case 'low':
      return 2;
    default:
      return 3; // 未設定・想定外は末尾
  }
}

List<PurchaseMemo> _sortMemos(List<PurchaseMemo> items, PurchaseMemoSort sort) {
  switch (sort) {
    case PurchaseMemoSort.newest:
      return List.of(items); // 取得順（created_at 降順）
    case PurchaseMemoSort.oldest:
      return items.reversed.toList();
    case PurchaseMemoSort.name:
      final list = List.of(items)
        ..sort((a, b) =>
            (a.itemName ?? '').compareTo(b.itemName ?? ''));
      return list;
    case PurchaseMemoSort.priceHigh:
      final list = List.of(items)
        ..sort((a, b) => _comparePrice(a, b, highFirst: true));
      return list;
    case PurchaseMemoSort.priceLow:
      final list = List.of(items)
        ..sort((a, b) => _comparePrice(a, b, highFirst: false));
      return list;
    case PurchaseMemoSort.priorityHigh:
      final list = List.of(items)
        ..sort((a, b) => _priorityRank(a).compareTo(_priorityRank(b)));
      return list;
    case PurchaseMemoSort.checkHigh:
      final list = List.of(items)
        ..sort((a, b) => b.checkedCount.compareTo(a.checkedCount));
      return list;
  }
}

/// 価格比較。未設定（null）は常に末尾に寄せる。
int _comparePrice(PurchaseMemo a, PurchaseMemo b, {required bool highFirst}) {
  final pa = a.expectedPrice;
  final pb = b.expectedPrice;
  if (pa == null && pb == null) return 0;
  if (pa == null) return 1; // a を後ろへ
  if (pb == null) return -1; // b を後ろへ
  return highFirst ? pb.compareTo(pa) : pa.compareTo(pb);
}
