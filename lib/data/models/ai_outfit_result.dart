/// ai-outfit Edge Function の出力（仕様書 11.2）に対応するモデル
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
