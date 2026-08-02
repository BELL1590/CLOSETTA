/// Paywall を開いた理由の安全な分類（Phase UI-8 §3）。
///
/// 画面には呼び出し側から渡された文言をそのまま出すが、
/// **analytics へは本文を送らず、この分類だけを送る。**
enum PaywallReasonCategory {
  itemLimit,
  purchaseMemoLimit,
  aiCredit,
  shareLimit,
  unknown;

  /// analytics へ送る値（スネークケース）。
  String get value => switch (this) {
        PaywallReasonCategory.itemLimit => 'item_limit',
        PaywallReasonCategory.purchaseMemoLimit => 'purchase_memo_limit',
        PaywallReasonCategory.aiCredit => 'ai_credit',
        PaywallReasonCategory.shareLimit => 'share_limit',
        PaywallReasonCategory.unknown => 'unknown',
      };
}

/// 制限理由の本文から安全な分類を導出する。
///
/// 本文は `UsageLimitService` などが組み立てる日本語文言で、件数などの
/// 可変値を含む。ここでは特徴語だけを見て分類し、本文は保持しない。
PaywallReasonCategory classifyPaywallReason(String? reason) {
  final r = reason?.trim() ?? '';
  if (r.isEmpty) return PaywallReasonCategory.unknown;
  if (r.contains('購入予定メモ')) return PaywallReasonCategory.purchaseMemoLimit;
  if (r.contains('AIコーデ') || r.contains('AIクレジット') || r.contains('クレジット')) {
    return PaywallReasonCategory.aiCredit;
  }
  if (r.contains('共有カード') || r.contains('シェア')) {
    return PaywallReasonCategory.shareLimit;
  }
  if (r.contains('登録上限') || r.contains('アイテム')) {
    return PaywallReasonCategory.itemLimit;
  }
  return PaywallReasonCategory.unknown;
}
