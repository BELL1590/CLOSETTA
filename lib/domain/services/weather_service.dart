import 'package:flutter/foundation.dart' show debugPrint;

import '../../config/env.dart';
import '../../data/datasources/mock/mock_data.dart';
import '../../data/models/user_profile.dart';
import '../../data/models/weather_context.dart';
import '../../data/repositories/weather_repository.dart';

/// 天気取得のオーケストレーション。
class WeatherService {
  final WeatherRepository _repo;
  WeatherService(this._repo);

  /// 天気連動は「ユーザーが明示的にOFFにしない限りON」。
  /// 既存データで weather_enabled が null/未設定でも true 扱い（model 側で ?? true）。
  static bool weatherEnabledOf(UserProfile? user) =>
      user?.weatherEnabled ?? true;

  /// 地域が設定済みかつ天気連動ONなら取得対象（API呼び出し可否の判定）。
  static bool shouldFetch(UserProfile? user) {
    if (user == null) return false;
    if (!weatherEnabledOf(user)) return false;
    final pref = user.prefecture;
    return pref != null && pref.isNotEmpty;
  }

  /// ユーザーの登録地域から今日の天気（WeatherContext）を取得。
  /// 天気連動OFF・地域未設定なら null（Home は案内/フォールバック表示）。
  /// 取得失敗時も null。
  Future<WeatherContext?> todayWeather(UserProfile? user) async {
    if (Env.useMock) return MockData.instance.weatherContext;

    final weatherEnabled = weatherEnabledOf(user);
    if (weatherEnabled == false) {
      debugPrint('[weather] return null: weatherEnabled is false');
      return null;
    }
    final pref = user?.prefecture;
    if (pref == null || pref.isEmpty) {
      debugPrint('[weather] return null: prefecture is empty（地域未設定）');
      return null;
    }
    try {
      return await _repo.fetchWeatherContext(user!);
    } catch (e) {
      debugPrint('[weather] todayWeather error type=${e.runtimeType}');
      return null;
    }
  }
}
