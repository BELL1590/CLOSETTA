import 'package:supabase_flutter/supabase_flutter.dart';
import '../datasources/supabase/supabase_client.dart';
import '../models/ai_outfit_result.dart';
import '../models/weather_forecast.dart';

/// 利用上限到達を表す例外（UI 側で Paywall を出す）
class LimitReachedException implements Exception {
  final String message;
  final bool isPremium;
  LimitReachedException(this.message, {this.isPremium = false});
}

/// Edge Functions（AI・天気）を叩くリポジトリ
class AiRepository {
  SupabaseClient get _db => SupabaseService.client;

  Future<T> _invoke<T>(
    String fn,
    Map<String, dynamic> body,
    T Function(Map<String, dynamic>) parse,
  ) async {
    try {
      final res = await _db.functions.invoke(fn, body: body);
      final map = _asMap(res.data);

      // 念のため 2xx でも limit_reached を確認
      if (map['limit_reached'] == true) {
        throw LimitReachedException(
          (map['error'] ?? '利用上限に達しました').toString(),
          isPremium: map['is_premium'] == true,
        );
      }
      return parse(map);
    } on FunctionException catch (e) {
      // supabase_flutter v2 は 4xx/5xx で FunctionException を投げる。
      // Edge Function は上限時に 402 + limit_reached を返す。
      final map = _asMap(e.details);
      if (e.status == 402 || map['limit_reached'] == true) {
        throw LimitReachedException(
          (map['error'] ?? '利用上限に達しました').toString(),
          isPremium: map['is_premium'] == true,
        );
      }
      throw Exception((map['error'] ?? 'リクエストに失敗しました（${e.status}）').toString());
    }
  }

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

  Future<AiOutfitResult> generateOutfit({
    required String scene,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) {
    return _invoke('ai-outfit', {
      'scene': scene,
      'mood': mood,
      'use_item_ids': useItemIds,
      'avoid_item_ids': avoidItemIds,
      'weather_enabled': weatherEnabled,
    }, AiOutfitResult.fromMap);
  }

  Future<Map<String, dynamic>> runDiagnosis({
    String diagnosisType = 'simple_closet',
  }) {
    return _invoke('ai-diagnosis', {'diagnosis_type': diagnosisType}, (m) => m);
  }

  Future<Map<String, dynamic>> shoppingCheck(String purchaseMemoId) {
    return _invoke(
        'ai-shopping-check', {'purchase_memo_id': purchaseMemoId}, (m) => m);
  }

  Future<WeatherForecast> fetchWeather(String locationId) {
    return _invoke(
        'weather-fetch', {'location_id': locationId}, WeatherForecast.fromMap);
  }

  Future<Map<String, dynamic>> generateShareText({
    required String cardType,
    String? sourceId,
  }) {
    return _invoke('share-card-text', {
      'card_type': cardType,
      'source_id': sourceId,
    }, (m) => m);
  }
}
