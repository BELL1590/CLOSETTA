/// クライアント側の購読状態（RevenueCat CustomerInfo の正規化・Phase PROD-2）。
///
/// サーバー（Supabase）が最終的な plan の正。これは購入直後の即時UX用の
/// クライアント表示・Paywall 制御にのみ使う。個人情報・レシートは保持しない。
class SubscriptionState {
  /// premium entitlement が active か（解約後でも期限内なら true）。
  final bool isActivePremium;
  final DateTime? expiresAt;
  final bool willRenew;
  final String? productIdentifier;
  final String? store; // app_store / play_store / ...
  final String? periodType; // normal / trial / intro
  final String? managementUrl;

  const SubscriptionState({
    this.isActivePremium = false,
    this.expiresAt,
    this.willRenew = false,
    this.productIdentifier,
    this.store,
    this.periodType,
    this.managementUrl,
  });

  static const SubscriptionState free = SubscriptionState();

  bool get hasManagementUrl =>
      managementUrl != null && managementUrl!.isNotEmpty;
}

/// 購入・復元操作の結果種別（UI 文言分岐用・秘密情報は含めない）。
enum PurchaseOutcome {
  success,
  cancelled,
  pending,
  noEntitlement, // 復元したが Premium が見つからない
  network,
  storeUnavailable,
  productUnavailable,
  notAllowed,
  alreadyOwned,
  configuration,
  unknown,
}

/// 購入・復元の結果（成功時は state を伴う）。
class PurchaseResult {
  final PurchaseOutcome outcome;
  final SubscriptionState? state;
  const PurchaseResult(this.outcome, {this.state});

  bool get isSuccess => outcome == PurchaseOutcome.success;
}
