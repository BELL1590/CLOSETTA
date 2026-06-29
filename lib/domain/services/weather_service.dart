import '../../config/env.dart';
import '../../data/datasources/mock/mock_data.dart';
import '../../data/models/user_profile.dart';
import '../../data/models/weather_context.dart';
import '../../data/repositories/weather_repository.dart';

/// 天気取得のオーケストレーション。
class WeatherService {
  final WeatherRepository _repo;
  WeatherService(this._repo);

  /// 地域が設定済みかつ天気連動ONなら取得対象（API呼び出し可否の判定）。
  static bool shouldFetch(UserProfile? user) {
    if (user == null) return false;
    if (!(user.weatherEnabled)) return false;
    final pref = user.prefecture;
    return pref != null && pref.isNotEmpty;
  }

  /// ユーザーの登録地域から今日の天気（WeatherContext）を取得。
  /// 地域未設定・天気無効なら null（Home は地域設定案内を表示）。
  /// 取得失敗時も null（Home はフォールバック表示）。
  Future<WeatherContext?> todayWeather(UserProfile? user) async {
    if (Env.useMock) return MockData.instance.weatherContext;
    if (!shouldFetch(user)) return null;
    try {
      return await _repo.fetchWeatherContext(user!);
    } catch (_) {
      return null;
    }
  }
}
