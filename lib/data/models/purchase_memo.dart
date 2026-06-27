/// public.purchase_memos に対応する購入予定メモモデル
class PurchaseMemo {
  final String id;
  final String userId;
  final String? imageUrl;
  final String? itemName;
  final String? category;
  final String? color;
  final String? brand;
  final int? expectedPrice;
  final String? purchasePlaceMemo; // 自由記述のみ（外部リンク不可）
  final String? wantReason;
  final String? intendedScene;
  final String? hesitationReason;
  final String status; // considering | hold | planned | purchased | skipped
  final String? memo;

  const PurchaseMemo({
    required this.id,
    required this.userId,
    this.imageUrl,
    this.itemName,
    this.category,
    this.color,
    this.brand,
    this.expectedPrice,
    this.purchasePlaceMemo,
    this.wantReason,
    this.intendedScene,
    this.hesitationReason,
    this.status = 'considering',
    this.memo,
  });

  factory PurchaseMemo.fromMap(Map<String, dynamic> map) => PurchaseMemo(
        id: map['id'] as String,
        userId: (map['user_id'] as String?) ?? '',
        imageUrl: map['image_url'] as String?,
        itemName: map['item_name'] as String?,
        category: map['category'] as String?,
        color: map['color'] as String?,
        brand: map['brand'] as String?,
        expectedPrice: (map['expected_price'] as num?)?.toInt(),
        purchasePlaceMemo: map['purchase_place_memo'] as String?,
        wantReason: map['want_reason'] as String?,
        intendedScene: map['intended_scene'] as String?,
        hesitationReason: map['hesitation_reason'] as String?,
        status: (map['status'] as String?) ?? 'considering',
        memo: map['memo'] as String?,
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
        'color': color,
        'brand': brand,
        'expected_price': expectedPrice,
        'purchase_place_memo': purchasePlaceMemo,
        'want_reason': wantReason,
        'intended_scene': intendedScene,
        'hesitation_reason': hesitationReason,
        'status': status,
        'memo': memo,
      };
}
