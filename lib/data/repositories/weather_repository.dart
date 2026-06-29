import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../shared/data/japan_municipalities.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/user_profile.dart';
import '../models/weather_context.dart';

/// get-weather Edge Function 経由で実天気（WeatherContext）を取得。
/// WeatherAPI.com の API キーは Edge Function 側の secret。Flutter には置かない。
///
/// get-weather の呼び出しはこの fetchWeatherContext に集約する（唯一の経路）。
/// functions.invoke だと body が空（received body: {}）になる事象があったため、
/// 直接 HTTP POST（jsonEncode + Authorization/apikey/Content-Type）で呼び出す。
class WeatherRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  /// 登録地域に応じた天気を取得。地域情報は profile から渡す。
  /// 未ログイン（accessToken/user_id なし）や取得失敗時は null（クラッシュさせない）。
  Future<WeatherContext?> fetchWeatherContext(UserProfile user) async {
    debugPrint('[weather] fetchWeatherContext called');
    if (Env.useMock) return MockData.instance.weatherContext;

    final session = _db.auth.currentSession;
    final accessToken = session?.accessToken;
    final userId = _db.auth.currentUser?.id;
    if (accessToken == null || userId == null) {
      debugPrint(
          '[weather] currentSession/accessToken is null. skip get-weather.');
      return null;
    }

    final requestBody = buildRequestBody(userId: userId, user: user);
    // body が届かない環境向けに query にも同値を付ける（body と query の二重送信）。
    final uri = Uri.parse('${Env.supabaseUrl}/functions/v1/get-weather')
        .replace(queryParameters: buildQueryParams(requestBody));
    debugPrint('[weather] get-weather uri: $uri');
    debugPrint('[weather] get-weather body: $requestBody');

    try {
      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'apikey': Env.supabaseAnonKey,
          'Content-Type': 'application/json',
        },
        body: jsonEncode(requestBody),
      );
      debugPrint('[weather] get-weather status: ${response.statusCode}');
      debugPrint('[weather] get-weather response: ${response.body}');
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      return WeatherContext.fromJson(Map<String, dynamic>.from(decoded));
    } catch (e) {
      debugPrint('[weather] get-weather error: $e');
      return null;
    }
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

  /// requestBody を URL query 用の Map<String,String> へ変換。
  /// null は空文字に。Edge 側は空文字を null 扱いにする（nullIfBlank）。
  static Map<String, String> buildQueryParams(Map<String, dynamic> body) {
    return {
      for (final e in body.entries) e.key: e.value?.toString() ?? '',
    };
  }
}
