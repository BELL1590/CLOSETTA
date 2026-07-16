import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// リワード広告の SSV セッション（Phase PROD-3）。
///
/// 視聴前に create-ad-reward-session（Verify JWT ON）で opaque な
/// session ID を発行し、AdMob の SSV custom_data に載せる。
/// 報酬付与はサーバー（admob-reward-ssv）が Google 署名検証後に行う。
/// クライアントの onUserEarnedReward だけでは付与しない。
class AdRewardRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// リワードセッションを作成して session ID を返す（失敗は null）。
  /// body に user_id は載せない（Edge が JWT から本人特定）。
  Future<String?> createRewardSession() async {
    if (Env.useMock || !Env.isSupabaseConfigured) return null;
    try {
      final res = await _db.functions.invoke(
        'create-ad-reward-session',
        body: const {'reward_type': 'ai_credit'},
      );
      final map = (res.data is Map)
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      final id = map['session_id']?.toString();
      return (id != null && id.isNotEmpty) ? id : null;
    } on FunctionException catch (e) {
      debugPrint('[ad-reward] session failed status=${e.status}');
      return null;
    } catch (_) {
      debugPrint('[ad-reward] session failed (unknown)');
      return null;
    }
  }
}
