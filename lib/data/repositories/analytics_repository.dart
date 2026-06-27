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

  /// feature_usage_logs 保存（機能利用ログ）
  Future<void> logFeatureUsage({
    required String featureName,
    int creditCost = 0,
    String? creditSource,
    String? apiProvider,
    String? apiModel,
    bool success = true,
    String? errorMessage,
    int? latencyMs,
  }) async {
    if (Env.useMock) {
      debugPrint('[feature_usage] $featureName success=$success');
      return;
    }
    try {
      final uid = SupabaseClientProvider.currentUserId;
      if (uid == null) return;
      await SupabaseClientProvider.client.from('feature_usage_logs').insert({
        'user_id': uid,
        'feature_name': featureName,
        'credit_cost': creditCost,
        'credit_source': creditSource,
        'api_provider': apiProvider,
        'api_model': apiModel,
        'success': success,
        'error_message': errorMessage,
        'latency_ms': latencyMs,
      });
    } catch (e) {
      debugPrint('[feature_usage] failed: $e');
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
