/// AIコーデ提案の出力（API_SPEC.md / 仕様書のJSONスキーマ）
class AiOutfitItem {
  final String itemId;
  final String role;
  final String reason;

  const AiOutfitItem({
    required this.itemId,
    required this.role,
    required this.reason,
  });

  factory AiOutfitItem.fromMap(Map<String, dynamic> map) => AiOutfitItem(
        itemId: (map['item_id'] ?? '').toString(),
        role: (map['role'] ?? '').toString(),
        reason: (map['reason'] ?? '').toString(),
      );
}

class AiOutfitResult {
  final String outfitTitle;
  final String weatherSummary;
  final List<AiOutfitItem> items;
  final String weatherPoint;
  final String styleComment;
  final String caution;
  final int score;

  const AiOutfitResult({
    required this.outfitTitle,
    this.weatherSummary = '',
    this.items = const [],
    this.weatherPoint = '',
    this.styleComment = '',
    this.caution = '',
    this.score = 0,
  });

  factory AiOutfitResult.fromMap(Map<String, dynamic> map) {
    final rawItems = (map['items'] is List) ? map['items'] as List : const [];
    return AiOutfitResult(
      outfitTitle: (map['outfit_title'] ?? '今日のコーデ').toString(),
      weatherSummary: (map['weather_summary'] ?? '').toString(),
      items: rawItems
          .whereType<Map>()
          .map((e) => AiOutfitItem.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      weatherPoint: (map['weather_point'] ?? '').toString(),
      styleComment: (map['style_comment'] ?? '').toString(),
      caution: (map['caution'] ?? '').toString(),
      score: (map['score'] is num) ? (map['score'] as num).toInt() : 0,
    );
  }
}

/// 診断結果（簡易クローゼット診断）
class DiagnosisResult {
  final int totalItems;
  final List<({String color, int count})> topColors;
  final List<({String category, int count})> topCategories;
  final int neverWornCount;
  final String aiComment;

  const DiagnosisResult({
    this.totalItems = 0,
    this.topColors = const [],
    this.topCategories = const [],
    this.neverWornCount = 0,
    this.aiComment = '',
  });

  factory DiagnosisResult.fromMap(Map<String, dynamic> map) {
    List<({String color, int count})> colors(dynamic v) => (v is List)
        ? v.whereType<Map>().map((e) => (
              color: (e['color'] ?? '').toString(),
              count: (e['count'] as num?)?.toInt() ?? 0,
            )).toList()
        : const [];
    List<({String category, int count})> cats(dynamic v) => (v is List)
        ? v.whereType<Map>().map((e) => (
              category: (e['category'] ?? '').toString(),
              count: (e['count'] as num?)?.toInt() ?? 0,
            )).toList()
        : const [];
    return DiagnosisResult(
      totalItems: (map['total_items'] as num?)?.toInt() ?? 0,
      topColors: colors(map['top_colors']),
      topCategories: cats(map['top_categories']),
      neverWornCount: (map['never_worn_count'] as num?)?.toInt() ?? 0,
      aiComment: (map['ai_comment'] ?? '').toString(),
    );
  }
}

/// 買い物前チェック結果
class ShoppingCheckResult {
  final int similarityScore;
  final int compatibilityScore;
  final String recommendationLevel; // ok | hold | skip
  final List<String> similarItemIds;
  final String aiComment;

  const ShoppingCheckResult({
    this.similarityScore = 0,
    this.compatibilityScore = 0,
    this.recommendationLevel = 'ok',
    this.similarItemIds = const [],
    this.aiComment = '',
  });

  factory ShoppingCheckResult.fromMap(Map<String, dynamic> map) {
    return ShoppingCheckResult(
      similarityScore: (map['similarity_score'] as num?)?.toInt() ?? 0,
      compatibilityScore: (map['compatibility_score'] as num?)?.toInt() ?? 0,
      recommendationLevel: (map['recommendation_level'] ?? 'ok').toString(),
      similarItemIds: (map['similar_item_ids'] is List)
          ? (map['similar_item_ids'] as List).map((e) => e.toString()).toList()
          : const [],
      aiComment: (map['ai_comment'] ?? '').toString(),
    );
  }
}
