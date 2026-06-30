/// プランごとの上限値（Phase 5.17 / 5.21）。
class UsageLimits {
  const UsageLimits({
    required this.maxItems,
    required this.maxStorageBytes,
    required this.maxPurchaseMemos,
  });

  final int maxItems;
  final int maxStorageBytes;
  final int maxPurchaseMemos;

  // Free（登録上限は BillingLimitService(PlanLimits.freeWardrobeItems) と同じ30件）
  static const int freeMaxItems = 30;
  static const int freeMaxStorageBytes = 300 * 1024 * 1024; // 300MB
  static const int freeMaxPurchaseMemos = 20; // Phase 5.21

  // Premium
  static const int premiumMaxItems = 1000;
  static const int premiumMaxStorageBytes = 5 * 1024 * 1024 * 1024; // 5GB
  static const int premiumMaxPurchaseMemos = 200; // Phase 5.21

  static const UsageLimits free = UsageLimits(
    maxItems: freeMaxItems,
    maxStorageBytes: freeMaxStorageBytes,
    maxPurchaseMemos: freeMaxPurchaseMemos,
  );

  static const UsageLimits premium = UsageLimits(
    maxItems: premiumMaxItems,
    maxStorageBytes: premiumMaxStorageBytes,
    maxPurchaseMemos: premiumMaxPurchaseMemos,
  );
}
