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
  });

  final int itemCount;
  final int imageCount;
  final int storageBytes;
  final int maxItems;
  final int maxStorageBytes;
  final bool isPremium;
  final String plan;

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
  }) {
    return UsageSummary(
      itemCount: itemCount ?? this.itemCount,
      imageCount: imageCount ?? this.imageCount,
      storageBytes: storageBytes ?? this.storageBytes,
      maxItems: maxItems ?? this.maxItems,
      maxStorageBytes: maxStorageBytes ?? this.maxStorageBytes,
      isPremium: isPremium ?? this.isPremium,
      plan: plan ?? this.plan,
    );
  }
}
