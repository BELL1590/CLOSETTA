import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/credit_balance.dart';

/// 課金（RevenueCat前提・v1スタブ）とクレジット残高
class BillingRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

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

  /// リワード広告視聴成功時に reward_credits を +1（モック対応）
  Future<void> grantRewardCredit() async {
    if (Env.useMock) {
      final c = MockData.instance.credit;
      MockData.instance.credit = c.copyWith(rewardCredits: c.rewardCredits + 1);
      return;
    }
    final current = await fetchCreditBalance();
    await _db.from('user_credit_balances').update({
      'reward_credits': current.rewardCredits + 1,
    }).eq('user_id', _uid);
    await _db.from('credit_transactions').insert({
      'user_id': _uid,
      'transaction_type': 'grant',
      'source': 'reward_ad',
      'amount': 1,
    });
  }

  /// Premium 状態の切替（v1は課金スタブ）
  Future<void> setPlan(String plan) async {
    if (Env.useMock) {
      MockData.instance.user = MockData.instance.user.copyWith(plan: plan);
      return;
    }
    await _db.from('users').update({'plan': plan}).eq('id', _uid);
  }
}
