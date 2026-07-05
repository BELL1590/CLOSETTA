import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../../core/utils/auth_error_log.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/ai_credit_result.dart';
import '../models/credit_balance.dart';

/// AIクレジットの消費/返却（Phase 5.30）。
/// クライアントは残高を直接書かず、Edge Function（consume-ai-credit /
/// refund-ai-credit）を呼ぶだけ。amount・user_id はサーバーが決める。
/// 二重消費/二重返却は request_id（→ サーバー側 idempotency_key）で防ぐ。
class AiCreditRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// 消費順（campaign → reward → subscription → purchased）。mock でも同順。
  static const _consumeOrder = [
    'campaign_credits',
    'reward_credits',
    'subscription_credits',
    'purchased_credits',
  ];

  /// AI利用開始時に 1 消費する。残高不足は [InsufficientCreditError]。
  Future<AiCreditConsumeResult> consume({
    required String requestId,
    required String feature,
  }) async {
    if (Env.useMock) return _mockConsume(requestId, feature);
    try {
      final res = await _db.functions.invoke('consume-ai-credit', body: {
        'requestId': requestId,
        'feature': feature,
      });
      final map = (res.data is Map)
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      if (map['success'] != true) {
        // 200 で success:false（想定外）も不足として扱う。
        throw const InsufficientCreditError();
      }
      return AiCreditConsumeResult.fromMap(requestId, map);
    } on FunctionException catch (e, st) {
      logAuthError('[ai-credit] consume failed:', e, st);
      final details = (e.details is Map)
          ? Map<String, dynamic>.from(e.details as Map)
          : const <String, dynamic>{};
      if (e.status == 402 || details['code'] == 'INSUFFICIENT_CREDIT') {
        throw InsufficientCreditError(
          (details['message'] ?? 'AIクレジットが不足しています').toString(),
        );
      }
      throw AppError('AIクレジットの消費に失敗しました（${e.status}）');
    } catch (e, st) {
      if (e is AppError) rethrow;
      logAuthError('[ai-credit] consume failed:', e, st);
      throw const AppError('AIクレジットの消費に失敗しました');
    }
  }

  /// AI失敗時に同一 request_id の消費を 1 回だけ返却する。
  Future<AiCreditRefundResult> refund({
    required String requestId,
    required String reason,
  }) async {
    if (Env.useMock) return _mockRefund(requestId, reason);
    try {
      final res = await _db.functions.invoke('refund-ai-credit', body: {
        'requestId': requestId,
        'reason': reason,
      });
      final map = (res.data is Map)
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      return AiCreditRefundResult.fromMap(requestId, map);
    } on FunctionException catch (e, st) {
      logAuthError('[ai-credit] refund failed:', e, st);
      throw AppError('AIクレジットの返却に失敗しました（${e.status}）');
    } catch (e, st) {
      if (e is AppError) rethrow;
      logAuthError('[ai-credit] refund failed:', e, st);
      throw const AppError('AIクレジットの返却に失敗しました');
    }
  }

  // ---------------- モック（Env.useMock 時・テスト/オフライン確認） ----------------

  AiCreditConsumeResult _mockConsume(String requestId, String feature) {
    final m = MockData.instance;
    // 冪等：同一 request_id は再消費しない
    final existingBucket = m.aiConsumedBuckets[requestId];
    if (existingBucket != null) {
      return AiCreditConsumeResult(
        requestId: requestId,
        balanceAfter: m.credit.total,
        alreadyProcessed: true,
        bucket: existingBucket,
      );
    }
    final bucket = _firstNonEmptyBucket(m.credit);
    if (bucket == null) {
      throw const InsufficientCreditError();
    }
    m.credit = _applyDelta(m.credit, bucket, -1);
    m.aiConsumedBuckets[requestId] = bucket;
    return AiCreditConsumeResult(
      requestId: requestId,
      balanceAfter: m.credit.total,
      alreadyProcessed: false,
      bucket: bucket,
    );
  }

  AiCreditRefundResult _mockRefund(String requestId, String reason) {
    final m = MockData.instance;
    if (m.aiRefundedRequests.contains(requestId)) {
      return AiCreditRefundResult(
        requestId: requestId,
        balanceAfter: m.credit.total,
        alreadyRefunded: true,
      );
    }
    final bucket = m.aiConsumedBuckets[requestId];
    if (bucket == null) {
      // 対応する消費が無い → no-op（安全に失敗扱い）
      return AiCreditRefundResult(
        requestId: requestId,
        balanceAfter: m.credit.total,
        ok: false,
        code: 'NO_CONSUME',
      );
    }
    m.credit = _applyDelta(m.credit, bucket, 1);
    m.aiRefundedRequests.add(requestId);
    return AiCreditRefundResult(
      requestId: requestId,
      balanceAfter: m.credit.total,
      alreadyRefunded: false,
    );
  }

  static String? _firstNonEmptyBucket(CreditBalance c) {
    for (final b in _consumeOrder) {
      if (_bucketValue(c, b) > 0) return b;
    }
    return null;
  }

  static int _bucketValue(CreditBalance c, String bucket) {
    switch (bucket) {
      case 'campaign_credits':
        return c.campaignCredits;
      case 'reward_credits':
        return c.rewardCredits;
      case 'subscription_credits':
        return c.subscriptionCredits;
      case 'purchased_credits':
        return c.purchasedCredits;
      default:
        return 0;
    }
  }

  static CreditBalance _applyDelta(
      CreditBalance c, String bucket, int delta) {
    switch (bucket) {
      case 'campaign_credits':
        return c.copyWith(campaignCredits: c.campaignCredits + delta);
      case 'reward_credits':
        return c.copyWith(rewardCredits: c.rewardCredits + delta);
      case 'subscription_credits':
        return c.copyWith(subscriptionCredits: c.subscriptionCredits + delta);
      case 'purchased_credits':
        return c.copyWith(purchasedCredits: c.purchasedCredits + delta);
      default:
        return c;
    }
  }
}
