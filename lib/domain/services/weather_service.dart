import '../../data/models/user_profile.dart';
import '../../data/models/weather_forecast.dart';
import '../../data/repositories/weather_repository.dart';
import '../../data/datasources/mock/mock_data.dart';
import '../../config/env.dart';

/// 天気取得のオーケストレーション
class WeatherService {
  final WeatherRepository _repo;
  WeatherService(this._repo);

  /// ユーザーの既定地域から今日の天気を取得。
  /// 地域未設定・天気無効・取得失敗時はモック天気を返す。
  Future<WeatherForecast> todayWeather(UserProfile? user) async {
    if (Env.useMock) return MockData.instance.weather;
    final locId = user?.defaultLocationId;
    if (locId == null || !(user?.weatherEnabled ?? true)) {
      return MockData.instance.weather;
    }
    try {
      return await _repo.fetchWeather(locId);
    } catch (_) {
      return MockData.instance.weather;
    }
  }
}
