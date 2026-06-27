import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/weather_forecast.dart';

/// weather-fetch Edge Function 経由で天気を取得
class WeatherRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  Future<WeatherForecast> fetchWeather(String locationId) async {
    if (Env.useMock) return MockData.instance.weather;
    final res =
        await _db.functions.invoke('weather-fetch', body: {'location_id': locationId});
    final data = res.data;
    final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    return WeatherForecast.fromMap(map);
  }
}
