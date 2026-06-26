/// public.wardrobe_items に対応するモデル
class WardrobeItem {
  final String id;
  final String userId;
  final String? imageUrl;
  final String? itemName;
  final String mainCategory;
  final String? subCategory;
  final String? color;
  final String? pattern;
  final String? material;
  final List<String> season;
  final List<String> scene;
  final String? brand;
  final int? purchasePrice;
  final DateTime? purchaseDate;
  final String? purchaseStoreMemo;
  final String? conditionStatus;
  final String ownershipStatus;
  final String? memo;
  final List<String> weatherTags;
  final bool isWaterproof;
  final bool isWarm;
  final bool isBreathable;
  final bool uvProtection;
  final int formalLevel;
  final bool travelFriendly;
  final bool commuteFriendly;
  final bool isArchived;

  // 着用統計（item_wear_stats から付与、任意）
  final int wearCount;
  final DateTime? lastWornDate;

  const WardrobeItem({
    required this.id,
    required this.userId,
    this.imageUrl,
    this.itemName,
    required this.mainCategory,
    this.subCategory,
    this.color,
    this.pattern,
    this.material,
    this.season = const [],
    this.scene = const [],
    this.brand,
    this.purchasePrice,
    this.purchaseDate,
    this.purchaseStoreMemo,
    this.conditionStatus,
    this.ownershipStatus = 'owned',
    this.memo,
    this.weatherTags = const [],
    this.isWaterproof = false,
    this.isWarm = false,
    this.isBreathable = false,
    this.uvProtection = false,
    this.formalLevel = 0,
    this.travelFriendly = false,
    this.commuteFriendly = false,
    this.isArchived = false,
    this.wearCount = 0,
    this.lastWornDate,
  });

  /// 1回あたり着用コスト（仕様書 6.8）。未着用なら null。
  double? get costPerWear {
    if (purchasePrice == null || wearCount <= 0) return null;
    return purchasePrice! / wearCount;
  }

  static List<String> _toStrList(dynamic v) =>
      (v is List) ? v.map((e) => e.toString()).toList() : const [];

  static DateTime? _toDate(dynamic v) =>
      (v is String && v.isNotEmpty) ? DateTime.tryParse(v) : null;

  factory WardrobeItem.fromMap(Map<String, dynamic> map) {
    return WardrobeItem(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      imageUrl: map['image_url'] as String?,
      itemName: map['item_name'] as String?,
      mainCategory: map['main_category'] as String,
      subCategory: map['sub_category'] as String?,
      color: map['color'] as String?,
      pattern: map['pattern'] as String?,
      material: map['material'] as String?,
      season: _toStrList(map['season']),
      scene: _toStrList(map['scene']),
      brand: map['brand'] as String?,
      purchasePrice: (map['purchase_price'] as num?)?.toInt(),
      purchaseDate: _toDate(map['purchase_date']),
      purchaseStoreMemo: map['purchase_store_memo'] as String?,
      conditionStatus: map['condition_status'] as String?,
      ownershipStatus: (map['ownership_status'] as String?) ?? 'owned',
      memo: map['memo'] as String?,
      weatherTags: _toStrList(map['weather_tags']),
      isWaterproof: (map['is_waterproof'] as bool?) ?? false,
      isWarm: (map['is_warm'] as bool?) ?? false,
      isBreathable: (map['is_breathable'] as bool?) ?? false,
      uvProtection: (map['uv_protection'] as bool?) ?? false,
      formalLevel: (map['formal_level'] as num?)?.toInt() ?? 0,
      travelFriendly: (map['travel_friendly'] as bool?) ?? false,
      commuteFriendly: (map['commute_friendly'] as bool?) ?? false,
      isArchived: (map['is_archived'] as bool?) ?? false,
      wearCount: (map['wear_count'] as num?)?.toInt() ?? 0,
      lastWornDate: _toDate(map['last_worn_date']),
    );
  }

  /// insert / update 用（id, user_id, 統計は含めない）
  Map<String, dynamic> toInsertMap() {
    return {
      'image_url': imageUrl,
      'item_name': itemName,
      'main_category': mainCategory,
      'sub_category': subCategory,
      'color': color,
      'pattern': pattern,
      'material': material,
      'season': season,
      'scene': scene,
      'brand': brand,
      'purchase_price': purchasePrice,
      'purchase_date': purchaseDate?.toIso8601String().split('T').first,
      'purchase_store_memo': purchaseStoreMemo,
      'condition_status': conditionStatus,
      'ownership_status': ownershipStatus,
      'memo': memo,
      'weather_tags': weatherTags,
      'is_waterproof': isWaterproof,
      'is_warm': isWarm,
      'is_breathable': isBreathable,
      'uv_protection': uvProtection,
      'formal_level': formalLevel,
      'travel_friendly': travelFriendly,
      'commute_friendly': commuteFriendly,
      'is_archived': isArchived,
    };
  }
}
