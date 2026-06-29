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
  /// Edge Function は Verify JWT 前提。RLS（user_id = auth.uid()）保護のため、
  /// 現在ログイン中ユーザーの user_id を body に含めて送る。
  /// user_id が取得できない（未ログイン）場合は null（取得失敗扱い・クラッシュさせない）。
  Future<WeatherContext?> fetchWeatherContext(UserProfile user) async {
    if (Env.useMock) return MockData.instance.weatherContext;
    final userId = SupabaseClientProvider.currentUserId;
    if (userId == null) return null;
    final res = await _db.functions.invoke(
      'get-weather',
      body: buildRequestBody(userId: userId, user: user),
    );
    final data = res.data;
    final map =
        data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    return WeatherContext.fromJson(map);
  }

  /// get-weather に渡す body を構築（user_id + 地域情報）。テスト用に分離。
  static Map<String, dynamic> buildRequestBody({
    required String userId,
    required UserProfile user,
  }) {
    return {
      'user_id': userId,
      'prefecture': user.prefecture,
      'city': user.city,
      'region_name': user.regionName,
      'weather_area': user.weatherArea,
    };
  }
}
