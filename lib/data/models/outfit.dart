import '../../core/utils/date_utils.dart';

/// public.outfit_items に対応
class OutfitItem {
  final String id;
  final String wardrobeItemId;
  final String? role;

  const OutfitItem({
    required this.id,
    required this.wardrobeItemId,
    this.role,
  });

  factory OutfitItem.fromMap(Map<String, dynamic> map) => OutfitItem(
        id: (map['id'] as String?) ?? '',
        wardrobeItemId: map['wardrobe_item_id'] as String,
        role: map['role'] as String?,
      );

  factory OutfitItem.fromJson(Map<String, dynamic> json) =>
      OutfitItem.fromMap(json);

  Map<String, dynamic> toJson() => {
        'wardrobe_item_id': wardrobeItemId,
        'role': role,
      };
}

/// public.outfits に対応するコーデモデル
class Outfit {
  final String id;
  final String userId;
  final String? name;
  final String? scene;
  final String? season;
  final bool aiGenerated;
  final bool favorite;
  final String? aiComment;
  final int? score;
  final DateTime? createdAt;
  final List<OutfitItem> items;

  const Outfit({
    required this.id,
    required this.userId,
    this.name,
    this.scene,
    this.season,
    this.aiGenerated = false,
    this.favorite = false,
    this.aiComment,
    this.score,
    this.createdAt,
    this.items = const [],
  });

  factory Outfit.fromMap(Map<String, dynamic> map) {
    final rawItems = (map['outfit_items'] is List)
        ? (map['outfit_items'] as List)
        : const [];
    return Outfit(
      id: map['id'] as String,
      userId: (map['user_id'] as String?) ?? '',
      name: map['name'] as String?,
      scene: map['scene'] as String?,
      season: map['season'] as String?,
      aiGenerated: (map['ai_generated'] as bool?) ?? false,
      favorite: (map['favorite'] as bool?) ?? false,
      aiComment: map['ai_comment'] as String?,
      score: (map['score'] as num?)?.toInt(),
      createdAt: AppDateUtils.parse(map['created_at']),
      items: rawItems
          .whereType<Map>()
          .map((e) => OutfitItem.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  factory Outfit.fromJson(Map<String, dynamic> json) => Outfit.fromMap(json);

  /// insert 用（id・user_id・items は含めない。name は NOT NULL）。
  Map<String, dynamic> toJson() => {
        'name': (name == null || name!.trim().isEmpty) ? 'コーデ' : name,
        'scene': scene,
        'season': season,
        'ai_generated': aiGenerated,
        'favorite': favorite,
        'ai_comment': aiComment,
        'score': score,
      };
}
