import 'package:flutter/foundation.dart';
import '../../config/env.dart';
import '../../core/constants/analytics_events.dart';
import '../../data/datasources/supabase/supabase_client.dart';
import 'analytics_service.dart';

/// リワード広告サービス（仕様書 2.5 / 12.3）
///
/// v1 では AdMob 連携前提の枠だけ用意し、視聴成功はモックする。
class AdsService {
  /// リワード広告を表示（モック）。視聴成功で true。
  static Future<bool> showRewardedAd({required String placement}) async {
    await AnalyticsService.log(AnalyticsEvents.rewardAdStarted,
        properties: {'placement': placement});

    // 実機では AdMob のリワード広告表示をここで行う。
    // v1 はモック：擬似的に視聴完了とみなす。
    await Future<void>.delayed(const Duration(milliseconds: 600));
    const success = true;

    if (success) {
      await _recordAdEvent(placement: placement, eventType: 'reward_completed');
      await AnalyticsService.log(AnalyticsEvents.rewardAdCompleted,
          properties: {'placement': placement});
    }
    return success;
  }

  static Future<void> _recordAdEvent({
    required String placement,
    required String eventType,
  }) async {
    if (!Env.isConfigured) {
      debugPrint('[ad_event] $eventType @ $placement');
      return;
    }
    try {
      final uid = SupabaseService.currentUser?.id;
      await SupabaseService.client.from('ad_events').insert({
        'user_id': uid,
        'ad_format': 'rewarded',
        'placement': placement,
        'event_type': eventType,
        'network': 'admob_mock',
      });
    } catch (e) {
      debugPrint('[ad_event] failed: $e');
    }
  }
}
