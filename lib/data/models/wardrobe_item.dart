import '../../core/utils/cost_per_wear_utils.dart';
import '../../core/utils/date_utils.dart';

/// public.wardrobe_items に対応する服・小物モデル
class WardrobeItem {
  final String id;
  final String userId;
  final String? imageUrl;
  // 画像（Storage 正・signed URLは表示時に生成）
  final String? imageStoragePath;
  final String? thumbnailStoragePath;
  final String? imageLocalPath;
  final int? imageSizeBytes;
  final int? thumbnailSizeBytes;
  final int? originalImageSizeBytes;
  final int? imageWidth;
  final int? imageHeight;
  final String? imageMimeType;
  final bool imageCompressed;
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
  final bool isWaterproof;
  final bool isWarm;
  final bool isBreathable;
  final bool uvProtection;
  final bool travelFriendly;
  final bool commuteFriendly;
  final bool isArchived;

  // item_wear_stats からの付与情報（任意）
  final int wearCount;
  final DateTime? lastWornDate;

  /// トレンドタグ（Phase 5.34B・AI画像タグ付け由来。既存アイテムは空）。
  final List<String> trendTags;

  const WardrobeItem({
    required this.id,
    required this.userId,
    this.imageUrl,
    this.imageStoragePath,
    this.thumbnailStoragePath,
    this.imageLocalPath,
    this.imageSizeBytes,
    this.thumbnailSizeBytes,
    this.originalImageSizeBytes,
    this.imageWidth,
    this.imageHeight,
    this.imageMimeType,
    this.imageCompressed = false,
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
    this.isWaterproof = false,
    this.isWarm = false,
    this.isBreathable = false,
    this.uvProtection = false,
    this.travelFriendly = false,
    this.commuteFriendly = false,
    this.isArchived = false,
    this.wearCount = 0,
    this.lastWornDate,
    this.trendTags = const [],
  });

  /// 1回あたり着用コスト（未着用なら null）
  double? get costPerWear => CostPerWearUtils.calculate(
      purchasePrice: purchasePrice, wearCount: wearCount);

  String get costPerWearLabel => CostPerWearUtils.label(
      purchasePrice: purchasePrice, wearCount: wearCount);

  /// 天候適性タグの表示用リスト
  List<String> get weatherTagLabels => [
        if (isWaterproof) '防水',
        if (isWarm) '防寒',
        if (isBreathable) '通気',
        if (uvProtection) 'UV対策',
        if (travelFriendly) '旅行向き',
        if (commuteFriendly) '通勤向き',
      ];

  static List<String> _strList(dynamic v) =>
      (v is List) ? v.map((e) => e.toString()).toList() : const [];

  factory WardrobeItem.fromMap(Map<String, dynamic> map) {
    return WardrobeItem(
      id: map['id'] as String,
      userId: (map['user_id'] as String?) ?? '',
      imageUrl: map['image_url'] as String?,
      imageStoragePath: map['image_storage_path'] as String?,
      thumbnailStoragePath: map['thumbnail_storage_path'] as String?,
      imageLocalPath: map['image_local_path'] as String?,
      imageSizeBytes: (map['image_size_bytes'] as num?)?.toInt(),
      thumbnailSizeBytes: (map['thumbnail_size_bytes'] as num?)?.toInt(),
      originalImageSizeBytes:
          (map['original_image_size_bytes'] as num?)?.toInt(),
      imageWidth: (map['image_width'] as num?)?.toInt(),
      imageHeight: (map['image_height'] as num?)?.toInt(),
      imageMimeType: map['image_mime_type'] as String?,
      imageCompressed: (map['image_compressed'] as bool?) ?? false,
      itemName: map['item_name'] as String?,
      mainCategory: map['main_category'] as String,
      subCategory: map['sub_category'] as String?,
      color: map['color'] as String?,
      pattern: map['pattern'] as String?,
      material: map['material'] as String?,
      season: _strList(map['season']),
      scene: _strList(map['scene']),
      brand: map['brand'] as String?,
      purchasePrice: (map['purchase_price'] as num?)?.toInt(),
      purchaseDate: AppDateUtils.parse(map['purchase_date']),
      purchaseStoreMemo: map['purchase_store_memo'] as String?,
      conditionStatus: map['condition_status'] as String?,
      ownershipStatus: (map['ownership_status'] as String?) ?? 'owned',
      memo: map['memo'] as String?,
      isWaterproof: (map['is_waterproof'] as bool?) ?? false,
      isWarm: (map['is_warm'] as bool?) ?? false,
      isBreathable: (map['is_breathable'] as bool?) ?? false,
      uvProtection: (map['uv_protection'] as bool?) ?? false,
      travelFriendly: (map['travel_friendly'] as bool?) ?? false,
      commuteFriendly: (map['commute_friendly'] as bool?) ?? false,
      isArchived: (map['is_archived'] as bool?) ?? false,
      wearCount: (map['wear_count'] as num?)?.toInt() ?? 0,
      lastWornDate: AppDateUtils.parse(map['last_worn_date']),
      trendTags: _strList(map['trend_tags']),
    );
  }

  factory WardrobeItem.fromJson(Map<String, dynamic> json) =>
      WardrobeItem.fromMap(json);

  /// 画像関連フィールドをすべてクリアしたコピー（画像削除用）。
  /// copyWithImage は null を「変更なし」と扱うため、明示的なクリア手段を用意する。
  WardrobeItem clearImageFields() {
    return WardrobeItem(
      id: id,
      userId: userId,
      imageUrl: null,
      imageStoragePath: null,
      thumbnailStoragePath: null,
      imageLocalPath: null,
      imageSizeBytes: null,
      thumbnailSizeBytes: null,
      originalImageSizeBytes: null,
      imageWidth: null,
      imageHeight: null,
      imageMimeType: null,
      imageCompressed: false,
      itemName: itemName,
      mainCategory: mainCategory,
      subCategory: subCategory,
      color: color,
      pattern: pattern,
      material: material,
      season: season,
      scene: scene,
      brand: brand,
      purchasePrice: purchasePrice,
      purchaseDate: purchaseDate,
      purchaseStoreMemo: purchaseStoreMemo,
      conditionStatus: conditionStatus,
      ownershipStatus: ownershipStatus,
      memo: memo,
      isWaterproof: isWaterproof,
      isWarm: isWarm,
      isBreathable: isBreathable,
      uvProtection: uvProtection,
      travelFriendly: travelFriendly,
      commuteFriendly: commuteFriendly,
      isArchived: isArchived,
      wearCount: wearCount,
      lastWornDate: lastWornDate,
      trendTags: trendTags,
    );
  }

  /// DB の画像カラムを null/false へ更新するための Map。
  static const Map<String, dynamic> clearedImageColumns = {
    'image_storage_path': null,
    'thumbnail_storage_path': null,
    'image_url': null,
    'image_local_path': null,
    'image_size_bytes': null,
    'thumbnail_size_bytes': null,
    'original_image_size_bytes': null,
    'image_width': null,
    'image_height': null,
    'image_mime_type': null,
    'image_compressed': false,
  };

  /// 画像関連フィールドだけを差し替えたコピー（登録/編集時のアップロード反映用）。
  WardrobeItem copyWithImage({
    String? id,
    String? imageUrl,
    String? imageStoragePath,
    String? thumbnailStoragePath,
    String? imageLocalPath,
    int? imageSizeBytes,
    int? thumbnailSizeBytes,
    int? originalImageSizeBytes,
    int? imageWidth,
    int? imageHeight,
    String? imageMimeType,
    bool? imageCompressed,
  }) {
    return WardrobeItem(
      id: id ?? this.id,
      userId: userId,
      imageUrl: imageUrl ?? this.imageUrl,
      imageStoragePath: imageStoragePath ?? this.imageStoragePath,
      thumbnailStoragePath: thumbnailStoragePath ?? this.thumbnailStoragePath,
      imageLocalPath: imageLocalPath ?? this.imageLocalPath,
      imageSizeBytes: imageSizeBytes ?? this.imageSizeBytes,
      thumbnailSizeBytes: thumbnailSizeBytes ?? this.thumbnailSizeBytes,
      originalImageSizeBytes:
          originalImageSizeBytes ?? this.originalImageSizeBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      imageMimeType: imageMimeType ?? this.imageMimeType,
      imageCompressed: imageCompressed ?? this.imageCompressed,
      itemName: itemName,
      mainCategory: mainCategory,
      subCategory: subCategory,
      color: color,
      pattern: pattern,
      material: material,
      season: season,
      scene: scene,
      brand: brand,
      purchasePrice: purchasePrice,
      purchaseDate: purchaseDate,
      purchaseStoreMemo: purchaseStoreMemo,
      conditionStatus: conditionStatus,
      ownershipStatus: ownershipStatus,
      memo: memo,
      isWaterproof: isWaterproof,
      isWarm: isWarm,
      isBreathable: isBreathable,
      uvProtection: uvProtection,
      travelFriendly: travelFriendly,
      commuteFriendly: commuteFriendly,
      isArchived: isArchived,
      wearCount: wearCount,
      lastWornDate: lastWornDate,
      trendTags: trendTags,
    );
  }

  /// 完全な JSON（id・user_id 含む）。
  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        ...toInsertMap(),
      };

  /// insert/update 用（id・user_id・統計は含めない）。
  /// item_name は DB の NOT NULL 制約に合わせてコアレスする。
  Map<String, dynamic> toInsertMap() => {
        'image_url': imageUrl,
        'image_storage_path': imageStoragePath,
        'thumbnail_storage_path': thumbnailStoragePath,
        'image_local_path': imageLocalPath,
        'image_size_bytes': imageSizeBytes,
        'thumbnail_size_bytes': thumbnailSizeBytes,
        'original_image_size_bytes': originalImageSizeBytes,
        'image_width': imageWidth,
        'image_height': imageHeight,
        'image_mime_type': imageMimeType,
        'image_compressed': imageCompressed,
        'item_name': (itemName == null || itemName!.trim().isEmpty)
            ? mainCategory
            : itemName,
        'main_category': mainCategory,
        'sub_category': subCategory,
        'color': color,
        'pattern': pattern,
        'material': material,
        'season': season,
        'scene': scene,
        'brand': brand,
        'purchase_price': purchasePrice,
        'purchase_date': AppDateUtils.toIsoDate(purchaseDate),
        'purchase_store_memo': purchaseStoreMemo,
        'condition_status': conditionStatus,
        'ownership_status': ownershipStatus,
        'memo': memo,
        'is_waterproof': isWaterproof,
        'is_warm': isWarm,
        'is_breathable': isBreathable,
        'uv_protection': uvProtection,
        'travel_friendly': travelFriendly,
        'commute_friendly': commuteFriendly,
        'is_archived': isArchived,
        'trend_tags': trendTags,
      };
}
