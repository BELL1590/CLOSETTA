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

  /// Phase 5.31：AI実行の一意ID / 消費後の残高（サーバーが付与）。
  final String? requestId;
  final int? balanceAfter;

  const AiOutfitResult({
    required this.outfitTitle,
    this.weatherSummary = '',
    this.items = const [],
    this.weatherPoint = '',
    this.styleComment = '',
    this.caution = '',
    this.score = 0,
    this.requestId,
    this.balanceAfter,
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
      requestId: (map['request_id'] as String?),
      balanceAfter: (map['balance_after'] is num)
          ? (map['balance_after'] as num).toInt()
          : null,
    );
  }

  /// 登録済みアイテムのみへ再フィルタ（クライアント側の二重防御・Phase 5.31）。
  AiOutfitResult copyWithItems(List<AiOutfitItem> filtered) => AiOutfitResult(
        outfitTitle: outfitTitle,
        weatherSummary: weatherSummary,
        items: filtered,
        weatherPoint: weatherPoint,
        styleComment: styleComment,
        caution: caution,
        score: score,
        requestId: requestId,
        balanceAfter: balanceAfter,
      );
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
        ? v
            .whereType<Map>()
            .map((e) => (
                  color: (e['color'] ?? '').toString(),
                  count: (e['count'] as num?)?.toInt() ?? 0,
                ))
            .toList()
        : const [];
    List<({String category, int count})> cats(dynamic v) => (v is List)
        ? v
            .whereType<Map>()
            .map((e) => (
                  category: (e['category'] ?? '').toString(),
                  count: (e['count'] as num?)?.toInt() ?? 0,
                ))
            .toList()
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

/// public.ai_suggestions 1行に対応するモデル
class AiSuggestion {
  final String id;
  final String userId;
  final String suggestionType;
  final Map<String, dynamic>? inputJson;
  final Map<String, dynamic>? outputJson;
  final String? modelProvider;
  final String? modelName;
  final num? estimatedCost;

  const AiSuggestion({
    required this.id,
    required this.userId,
    required this.suggestionType,
    this.inputJson,
    this.outputJson,
    this.modelProvider,
    this.modelName,
    this.estimatedCost,
  });

  static Map<String, dynamic>? _obj(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  factory AiSuggestion.fromJson(Map<String, dynamic> json) => AiSuggestion(
        id: json['id'] as String,
        userId: (json['user_id'] as String?) ?? '',
        suggestionType: (json['suggestion_type'] ?? '').toString(),
        inputJson: _obj(json['input_json']),
        outputJson: _obj(json['output_json']),
        modelProvider: json['model_provider'] as String?,
        modelName: json['model_name'] as String?,
        estimatedCost: json['estimated_cost'] as num?,
      );

  Map<String, dynamic> toJson() => {
        'suggestion_type': suggestionType,
        'input_json': inputJson,
        'output_json': outputJson,
        'model_provider': modelProvider,
        'model_name': modelName,
        'estimated_cost': estimatedCost,
      };
}
