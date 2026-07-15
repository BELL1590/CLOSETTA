import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 購入直後の Supabase 同期（sync-revenuecat-subscription Edge Function）。
///
/// Webhook は非同期のため、購入・復元直後に本人 JWT で明示同期して
/// 上限・広告状態を安定させる。クライアントは plan を直接書かない
/// （Edge Function が RevenueCat Server API で検証して service_role 更新）。
class SubscriptionSyncRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// 本人の購読状態をサーバーへ同期する。
  /// body に user_id は載せない（Edge が JWT から本人特定）。
  /// 失敗しても例外は投げず false を返す（購入自体の成否とは分離）。
  Future<bool> sync() async {
    if (Env.useMock || !Env.isSupabaseConfigured) return false;
    if (SupabaseClientProvider.currentUserId == null) return false;
    try {
      final res = await _db.functions.invoke(
        'sync-revenuecat-subscription',
        body: const <String, dynamic>{},
      );
      final ok = res.status == 200;
      debugPrint('[sub-sync] status=${res.status}');
      return ok;
    } on FunctionException catch (e) {
      // status のみログ（本文・秘密情報は出さない）。
      debugPrint('[sub-sync] failed status=${e.status}');
      return false;
    } catch (_) {
      debugPrint('[sub-sync] failed (unknown)');
      return false;
    }
  }
}
