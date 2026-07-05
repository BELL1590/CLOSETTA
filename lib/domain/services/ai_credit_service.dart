import 'package:uuid/uuid.dart';

import '../../data/models/ai_credit_result.dart';
import '../../data/repositories/ai_credit_repository.dart';

/// AIクレジット消費/返却のオーケストレーション（Phase 5.30）。
/// AI機能側は「requestId を1回だけ生成 → consume → 生成 → 失敗なら refund」
/// という流れで使う。residual な二重消費は request_id（サーバー idempotency）で防ぐ。
class AiCreditService {
  final AiCreditRepository _repo;
  AiCreditService(this._repo);

  static const _uuid = Uuid();

  /// AI実行1回に対応する request_id を生成する（クライアント一意）。
  String newRequestId() => _uuid.v4();

  /// 1クレジット消費。残高不足は InsufficientCreditError を投げる。
  Future<AiCreditConsumeResult> consume({
    required String requestId,
    required String feature,
  }) =>
      _repo.consume(requestId: requestId, feature: feature);

  /// AI失敗時の返却（同一 request_id は二重返却しない）。
  Future<AiCreditRefundResult> refund({
    required String requestId,
    String reason = 'ai_generation_failed',
  }) =>
      _repo.refund(requestId: requestId, reason: reason);
}
