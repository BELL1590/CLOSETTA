import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../../core/utils/auth_error_log.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/credit_balance.dart';

/// 課金（RevenueCat前提・v1スタブ）とクレジット残高。
/// Phase 5.28：クレジット・plan の書き込みはクライアントから行わない。
/// 付与は Edge Function（grant-reward-credit）経由、plan 更新は将来の
/// ストア課金 Webhook（service_role）側で行う。
class BillingRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  static const _uuid = Uuid();

  Future<CreditBalance> fetchCreditBalance() async {
    if (Env.useMock) return MockData.instance.credit;
    final row = await _db
        .from('user_credit_balances')
        .select()
        .eq('user_id', _uid)
        .maybeSingle();
    if (row == null) return const CreditBalance();
    return CreditBalance.fromMap(Map<String, dynamic>.from(row));
  }

  /// リワード広告視聴成功時の reward_credits 付与（Phase 5.28 で Edge 化）。
  /// クライアントは DB を直接書かず、Edge Function を呼ぶだけ。
  /// 付与量（+1・24h期限）・1日3回上限・冪等性はサーバー側（RPC）で担保する。
  Future<void> grantRewardCredit() async {
    if (Env.useMock) {
      final c = MockData.instance.credit;
      MockData.instance.credit = c.copyWith(rewardCredits: c.rewardCredits + 1);
      return;
    }
    final idempotencyKey = _uuid.v4();
    try {
      final res = await _db.functions.invoke('grant-reward-credit', body: {
        'idempotency_key': idempotencyKey,
        'source': 'reward_ad',
      });
      final map = (res.data is Map)
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      if (map['limit_reached'] == true) {
        throw LimitReachedError(
          (map['error'] ?? '本日のリワード上限に達しました').toString(),
        );
      }
    } on FunctionException catch (e, st) {
      // status / details（user_credit_balances / credit_transactions / RLS 由来）を出す。
      logAuthError('[billing] reward credit failed:', e, st);
      final details = (e.details is Map)
          ? Map<String, dynamic>.from(e.details as Map)
          : const <String, dynamic>{};
      if (e.status == 402 || details['limit_reached'] == true) {
        throw LimitReachedError(
          (details['error'] ?? '本日のリワード上限に達しました').toString(),
        );
      }
      throw AppError('リワードの付与に失敗しました（${e.status}）');
    } catch (e, st) {
      // PostgrestException（permission denied / row-level security 等）や想定外も出す。
      logAuthError('[billing] reward credit failed:', e, st);
      rethrow;
    }
  }
}
