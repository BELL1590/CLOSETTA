import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/weather_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// get-weather 呼び出し body に地域情報が含まれ、
/// user_id を含まないことを検証（PROD-1A：本人特定は Edge 側の JWT）。
void main() {
  test('buildRequestBody は地域情報・lat/lon を含み、user_id は含まない', () {
    const user = UserProfile(
      id: 'u',
      prefecture: '埼玉県',
      city: '草加市',
      regionName: '埼玉県草加市',
      weatherArea: '草加市',
      weatherLat: 35.83,
      weatherLon: 139.80,
      municipalityCode: '11221',
    );
    final body = WeatherRepository.buildRequestBody(user: user);

    // PROD-1A：user_id / userId をリクエストに含めない
    expect(body.containsKey('user_id'), isFalse);
    expect(body.containsKey('userId'), isFalse);
    expect(body['prefecture'], '埼玉県');
    expect(body['city'], '草加市');
    expect(body['region_name'], '埼玉県草加市');
    expect(body['weather_area'], '草加市');
    expect(body['weather_lat'], 35.83);
    expect(body['weather_lon'], 139.80);
    expect(body['municipality_code'], '11221');
  });

  test('buildRequestBody は Map<String,dynamic>（jsonEncodeした String ではない）', () {
    const user = UserProfile(
      id: 'u',
      prefecture: '東京都',
      city: '渋谷区',
      weatherLat: 35.66,
      weatherLon: 139.70,
      municipalityCode: '13113',
    );
    final body = WeatherRepository.buildRequestBody(user: user);
    expect(body, isA<Map<String, dynamic>>());
    expect(body, isNot(isA<String>()));
    // 必須キーがすべて存在する（lat/lon/code 含む・user_id は含まない）
    for (final k in [
      'prefecture',
      'city',
      'region_name',
      'weather_area',
      'weather_lat',
      'weather_lon',
      'municipality_code',
    ]) {
      expect(body.containsKey(k), isTrue, reason: 'missing $k');
    }
    expect(body.containsKey('user_id'), isFalse);
    expect(body['weather_lat'], 35.66);
    expect(body['weather_lon'], 139.70);
    expect(body['municipality_code'], '13113');
  });

  test('buildQueryParams は全キーを String 化（null は空文字）・user_id なし', () {
    const user = UserProfile(
      id: 'u',
      prefecture: '埼玉県',
      city: '草加市',
      weatherLat: 35.83,
      weatherLon: 139.80,
      municipalityCode: '11221',
    );
    final body = WeatherRepository.buildRequestBody(user: user);
    final q = WeatherRepository.buildQueryParams(body);

    expect(q.containsKey('user_id'), isFalse);
    expect(q['prefecture'], '埼玉県');
    expect(q['city'], '草加市');
    expect(q['weather_lat'], '35.83');
    expect(q['weather_lon'], '139.8');
    expect(q['municipality_code'], '11221');
    // Map<String,String> 型である（query 用）
    expect(q, isA<Map<String, String>>());
  });

  test('buildQueryParams は null 値を空文字にする', () {
    const user = UserProfile(id: 'u'); // 地域なし
    final body = WeatherRepository.buildRequestBody(user: user);
    final q = WeatherRepository.buildQueryParams(body);
    expect(q['prefecture'], '');
    expect(q['weather_lat'], '');
    expect(q['municipality_code'], '');
  });

  test('profile に lat/lon が無い既存ユーザーでも prefecture+city から補完される', () {
    // 既存ユーザー想定（lat/lon null）
    const user = UserProfile(id: 'u', prefecture: '埼玉県', city: '草加市');
    final body = WeatherRepository.buildRequestBody(user: user);

    expect(body['weather_lat'], isNotNull);
    expect(body['weather_lon'], isNotNull);
    expect(body['weather_lat'], isA<double>());
    expect(body['weather_lon'], isA<double>());
    // 草加市の代表点コード
    expect(body['municipality_code'], '11221');
  });

  test('mockモードでは Function を呼ばず WeatherContext を返す（クラッシュしない）',
      () async {
    const user = UserProfile(id: 'u', prefecture: '埼玉県', city: '草加市');
    final ctx = await WeatherRepository().fetchWeatherContext(user);
    expect(ctx, isNotNull);
    expect(ctx, equals(MockData.instance.weatherContext));
  });
}
