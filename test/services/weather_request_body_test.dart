import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/weather_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// get-weather 呼び出し body に user_id と地域情報が含まれることを検証。
void main() {
  test('buildRequestBody は user_id と地域情報を含む', () {
    const user = UserProfile(
      id: 'u',
      prefecture: '埼玉県',
      city: '草加市',
      regionName: '埼玉県草加市',
      weatherArea: '草加市',
    );
    final body =
        WeatherRepository.buildRequestBody(userId: 'auth-123', user: user);

    expect(body['user_id'], 'auth-123');
    expect(body['prefecture'], '埼玉県');
    expect(body['city'], '草加市');
    expect(body['region_name'], '埼玉県草加市');
    expect(body['weather_area'], '草加市');
  });

  test('mockモードでは Function を呼ばず WeatherContext を返す（クラッシュしない）',
      () async {
    const user = UserProfile(id: 'u', prefecture: '埼玉県', city: '草加市');
    final ctx = await WeatherRepository().fetchWeatherContext(user);
    expect(ctx, isNotNull);
    expect(ctx, equals(MockData.instance.weatherContext));
  });
}
