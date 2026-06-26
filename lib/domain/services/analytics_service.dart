import 'package:flutter/foundation.dart';
import '../../config/env.dart';
import '../../data/datasources/supabase/supabase_client.dart';

/// イベント計測サービス（仕様書 13）
///
/// analytics_events への保存を log-event Edge Function 経由で行う。
/// 失敗してもアプリ動作を止めない（fire-and-forget）。
class AnalyticsService {
  static Future<void> log(
    String eventName, {
    Map<String, dynamic> properties = const {},
  }) async {
    if (!Env.isConfigured) {
      debugPrint('[analytics] $eventName $properties');
      return;
    }
    try {
      await SupabaseService.client.functions.invoke(
        'log-event',
        body: {
          'event_name': eventName,
          'properties': properties,
          'platform': defaultTargetPlatform.name,
          'app_version': '1.0.0',
        },
      );
    } catch (e) {
      debugPrint('[analytics] failed: $eventName ($e)');
    }
  }
}
