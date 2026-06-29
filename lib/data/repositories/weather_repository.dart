import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/user_profile.dart';
import '../models/weather_context.dart';

/// get-weather Edge Function 経由で実天気（WeatherContext）を取得。
/// WeatherAPI.com の API キーは Edge Function 側の secret。Flutter には置かない。
class WeatherRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// 登録地域に応じた天気を取得。地域情報は profile から渡す。
  /// Edge Function は JWT から user_id を検証し、weather_cache を介して返す。
  Future<WeatherContext> fetchWeatherContext(UserProfile user) async {
    if (Env.useMock) return MockData.instance.weatherContext;
    final res = await _db.functions.invoke('get-weather', body: {
      'prefecture': user.prefecture,
      'city': user.city,
      'region_name': user.regionName,
      'weather_area': user.weatherArea,
    });
    final data = res.data;
    final map =
        data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    return WeatherContext.fromJson(map);
  }
}
