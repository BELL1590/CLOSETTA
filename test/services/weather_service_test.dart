import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/domain/services/weather_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.15：WeatherService.shouldFetch（地域未設定/天気OFF時はAPIを呼ばない）。
void main() {
  test('null ユーザーは取得対象外', () {
    expect(WeatherService.shouldFetch(null), isFalse);
  });

  test('地域未設定は取得対象外', () {
    const u = UserProfile(id: 'u');
    expect(WeatherService.shouldFetch(u), isFalse);
  });

  test('天気連動OFFは取得対象外', () {
    const u = UserProfile(id: 'u', prefecture: '埼玉県', weatherEnabled: false);
    expect(WeatherService.shouldFetch(u), isFalse);
  });

  test('地域設定済み＋天気連動ONは取得対象', () {
    const u = UserProfile(
        id: 'u', prefecture: '埼玉県', city: '草加市', weatherEnabled: true);
    expect(WeatherService.shouldFetch(u), isTrue);
  });
}
