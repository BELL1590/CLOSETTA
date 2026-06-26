import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';
import '../models/app_user.dart';
import '../models/credit_balance.dart';
import '../../core/constants/prefectures.dart';

/// users / user_locations / user_credit_balances を扱うリポジトリ
class UserRepository {
  SupabaseClient get _db => SupabaseService.client;

  Future<AppUser?> fetchCurrentUser() async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) return null;
    final row =
        await _db.from('users').select().eq('id', uid).maybeSingle();
    if (row == null) return null;
    return AppUser.fromMap(row);
  }

  Future<void> saveOnboarding({
    required List<String> usagePurposes,
    required List<String> stylePreferences,
    required List<String> frequentScenes,
    String? displayName,
  }) async {
    final uid = SupabaseService.currentUser!.id;
    await _db.from('users').update({
      'usage_purposes': usagePurposes,
      'style_preferences': stylePreferences,
      'frequent_scenes': frequentScenes,
      if (displayName != null) 'display_name': displayName,
    }).eq('id', uid);
  }

  Future<void> completeOnboarding() async {
    final uid = SupabaseService.currentUser!.id;
    await _db
        .from('users')
        .update({'onboarding_completed': true}).eq('id', uid);
  }

  /// 地域を保存し default_location_id にひも付ける（v1は単一地域）
  Future<String> saveLocation({
    required String prefecture,
    String? city,
  }) async {
    final uid = SupabaseService.currentUser!.id;
    final latLon = Prefectures.latLonFor(prefecture);
    final areaLabel = city != null && city.isNotEmpty ? city : prefecture;

    final inserted = await _db
        .from('user_locations')
        .insert({
          'user_id': uid,
          'prefecture': prefecture,
          'city': city,
          'area_label': areaLabel,
          'latitude': latLon.lat,
          'longitude': latLon.lon,
          'is_default': true,
          'location_source': 'manual',
        })
        .select('id')
        .single();

    final locationId = inserted['id'] as String;
    await _db
        .from('users')
        .update({'default_location_id': locationId}).eq('id', uid);
    return locationId;
  }

  Future<CreditBalance> fetchCreditBalance() async {
    final uid = SupabaseService.currentUser!.id;
    final row = await _db
        .from('user_credit_balances')
        .select()
        .eq('user_id', uid)
        .maybeSingle();
    if (row == null) return const CreditBalance();
    return CreditBalance.fromMap(row);
  }

  /// リワード広告視聴成功時に reward_credits を +1（モック対応）
  Future<void> grantRewardCredit() async {
    final uid = SupabaseService.currentUser!.id;
    final current = await fetchCreditBalance();
    await _db.from('user_credit_balances').update({
      'reward_credits': current.rewardCredits + 1,
    }).eq('user_id', uid);

    await _db.from('credit_transactions').insert({
      'user_id': uid,
      'transaction_type': 'grant',
      'source': 'reward_ad',
      'amount': 1,
    });
  }

  /// Premium 状態の切替（v1は課金スタブのためUIから直接切替可能）
  Future<void> setPlan(String plan) async {
    final uid = SupabaseService.currentUser!.id;
    await _db.from('users').update({'plan': plan}).eq('id', uid);
  }
}
