// AIクレジット消費/返却の結果（Phase 5.30）。
// consume-ai-credit / refund-ai-credit Edge Function の出力に対応する。

class AiCreditConsumeResult {
  final String requestId;

  /// 消費後の総残高（サーバーが算出）。取得できなければ null。
  final int? balanceAfter;

  /// 同一 request_id で既に消費済み（二重消費させなかった）。
  final bool alreadyProcessed;

  /// 消費元バケット（campaign_credits / reward_credits / ...）。
  final String? bucket;

  const AiCreditConsumeResult({
    required this.requestId,
    this.balanceAfter,
    this.alreadyProcessed = false,
    this.bucket,
  });

  factory AiCreditConsumeResult.fromMap(String requestId, Map map) {
    int? toI(dynamic v) => (v is num) ? v.toInt() : null;
    return AiCreditConsumeResult(
      requestId: requestId,
      balanceAfter: toI(map['balanceAfter']),
      alreadyProcessed: map['alreadyProcessed'] == true,
      bucket: map['bucket'] as String?,
    );
  }
}

class AiCreditRefundResult {
  final String requestId;
  final int? balanceAfter;

  /// 同一 request_id で既に返却済み（二重返却させなかった）。
  final bool alreadyRefunded;

  /// 返却できたか（対応する消費が無い場合などは false）。
  final bool ok;

  /// 失敗コード（例: NO_CONSUME）。成功時は null。
  final String? code;

  const AiCreditRefundResult({
    required this.requestId,
    this.balanceAfter,
    this.alreadyRefunded = false,
    this.ok = true,
    this.code,
  });

  factory AiCreditRefundResult.fromMap(String requestId, Map map) {
    int? toI(dynamic v) => (v is num) ? v.toInt() : null;
    return AiCreditRefundResult(
      requestId: requestId,
      balanceAfter: toI(map['balanceAfter']),
      alreadyRefunded: map['alreadyRefunded'] == true,
      ok: map['success'] == true,
      code: map['code'] as String?,
    );
  }
}
