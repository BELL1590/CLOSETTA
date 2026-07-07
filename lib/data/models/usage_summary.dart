/// 現在ユーザーの使用状況（Phase 5.17）。
class UsageSummary {
  const UsageSummary({
    required this.itemCount,
    required this.imageCount,
    required this.storageBytes,
    required this.maxItems,
    required this.maxStorageBytes,
    required this.isPremium,
    required this.plan,
    this.purchaseMemoCount = 0,
    this.maxPurchaseMemos = 0,
    this.imageTaggingCount = 0,
    this.maxImageTagging = 0,
  });

  final int itemCount;
  final int imageCount;
  final int storageBytes;
  final int maxItems;
  final int maxStorageBytes;
  final bool isPremium;
  final String plan;

  // Phase 5.21：購入予定メモ数（件数のみで管理。画像容量は扱わない）
  final int purchaseMemoCount;
  final int maxPurchaseMemos;

  // Phase 5.32：画像入力補助（AI画像タグ付け）の累計使用回数と上限。
  // AIクレジットとは別枠（登録上限と同数：Free 30 / Premium 1000）。
  final int imageTaggingCount;
  final int maxImageTagging;

  double get memoUsageRate =>
      maxPurchaseMemos <= 0 ? 0 : purchaseMemoCount / maxPurchaseMemos;
  bool get isMemoLimitReached =>
      maxPurchaseMemos > 0 && purchaseMemoCount >= maxPurchaseMemos;

  double get itemUsageRate => maxItems <= 0 ? 0 : itemCount / maxItems;
  double get storageUsageRate =>
      maxStorageBytes <= 0 ? 0 : storageBytes / maxStorageBytes;

  bool get isItemLimitReached => itemCount >= maxItems;
  bool get isStorageLimitReached => storageBytes >= maxStorageBytes;

  bool get isNearItemLimit => itemUsageRate >= 0.8;
  bool get isNearStorageLimit => storageUsageRate >= 0.8;

  bool get isCriticalItemLimit => itemUsageRate >= 0.95;
  bool get isCriticalStorageLimit => storageUsageRate >= 0.95;

  /// 全体として最も逼迫している使用率（カードの注意文判定用）。
  double get worstUsageRate =>
      itemUsageRate >= storageUsageRate ? itemUsageRate : storageUsageRate;

  UsageSummary copyWith({
    int? itemCount,
    int? imageCount,
    int? storageBytes,
    int? maxItems,
    int? maxStorageBytes,
    bool? isPremium,
    String? plan,
    int? purchaseMemoCount,
    int? maxPurchaseMemos,
    int? imageTaggingCount,
    int? maxImageTagging,
  }) {
    return UsageSummary(
      itemCount: itemCount ?? this.itemCount,
      imageCount: imageCount ?? this.imageCount,
      storageBytes: storageBytes ?? this.storageBytes,
      maxItems: maxItems ?? this.maxItems,
      maxStorageBytes: maxStorageBytes ?? this.maxStorageBytes,
      isPremium: isPremium ?? this.isPremium,
      plan: plan ?? this.plan,
      purchaseMemoCount: purchaseMemoCount ?? this.purchaseMemoCount,
      maxPurchaseMemos: maxPurchaseMemos ?? this.maxPurchaseMemos,
      imageTaggingCount: imageTaggingCount ?? this.imageTaggingCount,
      maxImageTagging: maxImageTagging ?? this.maxImageTagging,
    );
  }
}
