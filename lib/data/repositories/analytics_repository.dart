import 'package:flutter/foundation.dart';

import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// analytics_events / ad_events を扱うリポジトリ
class AnalyticsRepository {
  /// log-event Edge Function 経由でイベント保存（fire-and-forget）
  Future<void> logEvent(
    String eventName,
    Map<String, dynamic> properties,
  ) async {
    if (Env.useMock) {
      debugPrint('[analytics] $eventName $properties');
      return;
    }
    try {
      await SupabaseClientProvider.client.functions.invoke('log-event', body: {
        'event_name': eventName,
        'properties': properties,
        'platform': defaultTargetPlatform.name,
        'app_version': '1.0.0',
      });
    } catch (e) {
      debugPrint('[analytics] failed: $eventName ($e)');
    }
  }

  /// ad_events 直接保存（広告イベント）
  Future<void> logAdEvent({
    required String placement,
    required String eventType,
    String adFormat = 'rewarded',
  }) async {
    if (Env.useMock) {
      debugPrint('[ad_event] $eventType @ $placement');
      return;
    }
    try {
      await SupabaseClientProvider.client.from('ad_events').insert({
        'user_id': SupabaseClientProvider.currentUserId,
        'ad_format': adFormat,
        'placement': placement,
        'event_type': eventType,
        'network': 'admob_mock',
      });
    } catch (e) {
      debugPrint('[ad_event] failed: $e');
    }
  }
}
