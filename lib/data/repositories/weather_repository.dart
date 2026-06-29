import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../shared/data/japan_municipalities.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/user_profile.dart';
import '../models/weather_context.dart';

/// get-weather Edge Function 経由で実天気（WeatherContext）を取得。
/// WeatherAPI.com の API キーは Edge Function 側の secret。Flutter には置かない。
class WeatherRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// 登録地域に応じた天気を取得。地域情報は profile から渡す。
  /// Edge Function は Verify JWT 前提。RLS（user_id = auth.uid()）保護のため、
  /// 現在ログイン中ユーザーの user_id を body に含めて送る。
  /// user_id が取得できない（未ログイン）場合は null（取得失敗扱い・クラッシュさせない）。
  Future<WeatherContext?> fetchWeatherContext(UserProfile user) async {
    if (Env.useMock) return MockData.instance.weatherContext;
    // 現在ログイン中ユーザーID（未ログインなら呼ばない）
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      debugPrint('[weather] currentUser is null. skip get-weather.');
      return null;
    }
    // body は Map<String, dynamic>。jsonEncode せず Map のまま渡す。
    final requestBody = buildRequestBody(userId: userId, user: user);
    debugPrint('[weather] get-weather body: $requestBody');
    final res = await _db.functions.invoke(
      'get-weather',
      body: requestBody,
      headers: const {'Content-Type': 'application/json'},
    );
    final data = res.data;
    final map =
        data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    return WeatherContext.fromJson(map);
  }

  /// get-weather に渡す body を構築（user_id + 地域情報 + 代表点 lat/lon）。
  /// profile に lat/lon が無い既存ユーザーは、ローカル市区町村データから
  /// prefecture+city で補完する（最低条件: body に lat/lon が入る）。テスト用に分離。
  static Map<String, dynamic> buildRequestBody({
    required String userId,
    required UserProfile user,
  }) {
    // profile 優先。無ければローカルデータで補完。
    double? lat = user.weatherLat;
    double? lon = user.weatherLon;
    String? code = user.municipalityCode;
    if (lat == null || lon == null) {
      final loc = JapanMunicipalities.find(user.prefecture ?? '', user.city);
      if (loc != null) {
        lat ??= loc.lat;
        lon ??= loc.lon;
        code ??= loc.code;
      }
    }
    return <String, dynamic>{
      'user_id': userId,
      'prefecture': user.prefecture,
      'city': user.city,
      'region_name': user.regionName,
      'weather_area': user.weatherArea,
      'weather_lat': lat,
      'weather_lon': lon,
      'municipality_code': code,
    };
  }
}
