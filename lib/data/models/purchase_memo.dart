/// 買う前チェックの項目定義（Phase 5.21）。
/// 買い物前チェックは独立機能ではなく、購入予定メモ内の補助チェック項目。
class PrePurchaseCheck {
  const PrePurchaseCheck._();

  /// (内部キー, 表示ラベル)。内部キーは DB(jsonb) 保存値。
  static const List<(String, String)> items = [
    ('not_duplicate', '似たアイテムをすでに持っていない'),
    ('easy_to_coordinate', '手持ち服と合わせやすい'),
    ('has_scene', '着る場面がある'),
    ('within_budget', '予算内に収まっている'),
    ('not_impulse', '勢い買いではない'),
  ];

  static const int totalCount = 5;

  static int checkedCount(Map<String, bool> map) =>
      items.where((e) => map[e.$1] == true).length;

  /// チェック数に応じた簡易判定。
  static String judgment(int checked) {
    if (checked >= 4) return '良い買い物かも';
    if (checked == 3) return '少し考えてもよさそう';
    return '今回は見送りでもいいかも';
  }
}

/// 優先度（任意）。
class PurchaseMemoPriority {
  static const Map<String, String> labels = {
    'low': '低',
    'mid': '中',
    'high': '高',
  };
  static const String defaultValue = 'mid';
}

/// public.purchase_memos に対応する購入予定メモモデル
class PurchaseMemo {
  final String id;
  final String userId;
  final String? imageUrl;
  final String? itemName;
  final String? category;
  final String? subCategory;
  final String? color;
  final String? brand;
  final int? expectedPrice;
  final String? purchasePlaceMemo; // 自由記述のみ（外部リンク不可）
  final String? wantReason;
  final String? intendedScene;
  final String? hesitationReason;
  final String status; // considering | hold | planned | purchased | skipped
  final String? memo;

  // Phase 5.21：優先度・商品URL・買う前チェック
  final String? priority; // low | mid | high
  final String? productUrl;
  final Map<String, bool> prePurchaseCheck;

  // Phase 5.21：画像（Storage 正・signed URLは表示時に生成）
  final String? imageStoragePath;
  final String? thumbnailStoragePath;
  final int? imageSizeBytes;
  final int? thumbnailSizeBytes;
  final int? originalImageSizeBytes;
  final int? imageWidth;
  final int? imageHeight;
  final String? imageMimeType;
  final bool imageCompressed;

  const PurchaseMemo({
    required this.id,
    required this.userId,
    this.imageUrl,
    this.itemName,
    this.category,
    this.subCategory,
    this.color,
    this.brand,
    this.expectedPrice,
    this.purchasePlaceMemo,
    this.wantReason,
    this.intendedScene,
    this.hesitationReason,
    this.status = 'considering',
    this.memo,
    this.priority,
    this.productUrl,
    this.prePurchaseCheck = const {},
    this.imageStoragePath,
    this.thumbnailStoragePath,
    this.imageSizeBytes,
    this.thumbnailSizeBytes,
    this.originalImageSizeBytes,
    this.imageWidth,
    this.imageHeight,
    this.imageMimeType,
    this.imageCompressed = false,
  });

  /// 買う前チェックの達成数（0〜5）。
  int get checkedCount => PrePurchaseCheck.checkedCount(prePurchaseCheck);

  /// 画像を1枚でも持っているか。
  bool get hasImage =>
      (imageStoragePath != null && imageStoragePath!.isNotEmpty) ||
      (thumbnailStoragePath != null && thumbnailStoragePath!.isNotEmpty) ||
      (imageUrl != null && imageUrl!.isNotEmpty);

  static Map<String, bool> _checkMap(dynamic v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          e.key.toString(): e.value == true,
      };
    }
    return const {};
  }

  factory PurchaseMemo.fromMap(Map<String, dynamic> map) => PurchaseMemo(
        id: map['id'] as String,
        userId: (map['user_id'] as String?) ?? '',
        imageUrl: map['image_url'] as String?,
        itemName: map['item_name'] as String?,
        category: map['category'] as String?,
        subCategory: map['sub_category'] as String?,
        color: map['color'] as String?,
        brand: map['brand'] as String?,
        expectedPrice: (map['expected_price'] as num?)?.toInt(),
        purchasePlaceMemo: map['purchase_place_memo'] as String?,
        wantReason: map['want_reason'] as String?,
        intendedScene: map['intended_scene'] as String?,
        hesitationReason: map['hesitation_reason'] as String?,
        status: (map['status'] as String?) ?? 'considering',
        memo: map['memo'] as String?,
        priority: map['priority'] as String?,
        productUrl: map['product_url'] as String?,
        prePurchaseCheck: _checkMap(map['pre_purchase_check']),
        imageStoragePath: map['image_storage_path'] as String?,
        thumbnailStoragePath: map['thumbnail_storage_path'] as String?,
        imageSizeBytes: (map['image_size_bytes'] as num?)?.toInt(),
        thumbnailSizeBytes: (map['thumbnail_size_bytes'] as num?)?.toInt(),
        originalImageSizeBytes:
            (map['original_image_size_bytes'] as num?)?.toInt(),
        imageWidth: (map['image_width'] as num?)?.toInt(),
        imageHeight: (map['image_height'] as num?)?.toInt(),
        imageMimeType: map['image_mime_type'] as String?,
        imageCompressed: (map['image_compressed'] as bool?) ?? false,
      );

  factory PurchaseMemo.fromJson(Map<String, dynamic> json) =>
      PurchaseMemo.fromMap(json);

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        ...toInsertMap(),
      };

  /// insert/update 用。item_name は DB の NOT NULL 制約に合わせてコアレス。
  Map<String, dynamic> toInsertMap() => {
        'image_url': imageUrl,
        'item_name': (itemName == null || itemName!.trim().isEmpty)
            ? '名称未設定'
            : itemName,
        'category': category,
        'sub_category': subCategory,
        'color': color,
        'brand': brand,
        'expected_price': expectedPrice,
        'purchase_place_memo': purchasePlaceMemo,
        'want_reason': wantReason,
        'intended_scene': intendedScene,
        'hesitation_reason': hesitationReason,
        'status': status,
        'memo': memo,
        'priority': priority,
        'product_url': productUrl,
        'pre_purchase_check': prePurchaseCheck,
        'image_storage_path': imageStoragePath,
        'thumbnail_storage_path': thumbnailStoragePath,
        'image_size_bytes': imageSizeBytes,
        'thumbnail_size_bytes': thumbnailSizeBytes,
        'original_image_size_bytes': originalImageSizeBytes,
        'image_width': imageWidth,
        'image_height': imageHeight,
        'image_mime_type': imageMimeType,
        'image_compressed': imageCompressed,
      };

  /// DB の画像カラムを null/false へ更新するための Map（画像のみ削除）。
  static const Map<String, dynamic> clearedImageColumns = {
    'image_storage_path': null,
    'thumbnail_storage_path': null,
    'image_url': null,
    'image_size_bytes': null,
    'thumbnail_size_bytes': null,
    'original_image_size_bytes': null,
    'image_width': null,
    'image_height': null,
    'image_mime_type': null,
    'image_compressed': false,
  };

  PurchaseMemo copyWith({
    String? id,
    String? itemName,
    String? category,
    String? subCategory,
    String? color,
    String? brand,
    int? expectedPrice,
    String? purchasePlaceMemo,
    String? wantReason,
    String? intendedScene,
    String? hesitationReason,
    String? status,
    String? memo,
    String? priority,
    String? productUrl,
    Map<String, bool>? prePurchaseCheck,
    String? imageStoragePath,
    String? thumbnailStoragePath,
    int? imageSizeBytes,
    int? thumbnailSizeBytes,
    int? originalImageSizeBytes,
    int? imageWidth,
    int? imageHeight,
    String? imageMimeType,
    bool? imageCompressed,
  }) {
    return PurchaseMemo(
      id: id ?? this.id,
      userId: userId,
      imageUrl: imageUrl,
      itemName: itemName ?? this.itemName,
      category: category ?? this.category,
      subCategory: subCategory ?? this.subCategory,
      color: color ?? this.color,
      brand: brand ?? this.brand,
      expectedPrice: expectedPrice ?? this.expectedPrice,
      purchasePlaceMemo: purchasePlaceMemo ?? this.purchasePlaceMemo,
      wantReason: wantReason ?? this.wantReason,
      intendedScene: intendedScene ?? this.intendedScene,
      hesitationReason: hesitationReason ?? this.hesitationReason,
      status: status ?? this.status,
      memo: memo ?? this.memo,
      priority: priority ?? this.priority,
      productUrl: productUrl ?? this.productUrl,
      prePurchaseCheck: prePurchaseCheck ?? this.prePurchaseCheck,
      imageStoragePath: imageStoragePath ?? this.imageStoragePath,
      thumbnailStoragePath: thumbnailStoragePath ?? this.thumbnailStoragePath,
      imageSizeBytes: imageSizeBytes ?? this.imageSizeBytes,
      thumbnailSizeBytes: thumbnailSizeBytes ?? this.thumbnailSizeBytes,
      originalImageSizeBytes:
          originalImageSizeBytes ?? this.originalImageSizeBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      imageMimeType: imageMimeType ?? this.imageMimeType,
      imageCompressed: imageCompressed ?? this.imageCompressed,
    );
  }

  /// 画像情報だけをクリアしたコピー（画像のみ削除）。
  PurchaseMemo clearImageFields() {
    return PurchaseMemo(
      id: id,
      userId: userId,
      imageUrl: null,
      itemName: itemName,
      category: category,
      subCategory: subCategory,
      color: color,
      brand: brand,
      expectedPrice: expectedPrice,
      purchasePlaceMemo: purchasePlaceMemo,
      wantReason: wantReason,
      intendedScene: intendedScene,
      hesitationReason: hesitationReason,
      status: status,
      memo: memo,
      priority: priority,
      productUrl: productUrl,
      prePurchaseCheck: prePurchaseCheck,
    );
  }
}
