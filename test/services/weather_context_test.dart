import 'package:closetta/data/models/weather_context.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.15：WeatherContext（get-weather 正規化JSON）。
void main() {
  Map<String, dynamic> sample({int rain = 20, double temp = 24}) => {
        'provider': 'weatherapi',
        'prefecture': '埼玉県',
        'city': '草加市',
        'locationName': '草加市',
        'current': {
          'tempC': temp,
          'feelslikeC': 25.1,
          'conditionText': '晴れ',
          'conditionIcon': 'https://x/icon.png',
          'conditionCode': 1000,
          'humidity': 60,
          'precipMm': 0.0,
          'windKph': 8.0,
          'uv': 5.0,
          'isDay': true,
        },
        'today': {
          'date': '2026-06-29',
          'maxTempC': 29.0,
          'minTempC': 21.0,
          'dailyChanceOfRain': rain,
          'conditionText': '晴れ',
        },
        'fetchedAt': '2026-06-29T03:00:00Z',
        'expiresAt': '2026-06-29T06:00:00Z',
        'isFromCache': false,
      };

  test('fromJson が current/today をパースする', () {
    final w = WeatherContext.fromJson(sample());
    expect(w.prefecture, '埼玉県');
    expect(w.city, '草加市');
    expect(w.tempC, 24);
    expect(w.feelslikeC, 25.1);
    expect(w.conditionText, '晴れ');
    expect(w.humidity, 60);
    expect(w.maxTempC, 29);
    expect(w.minTempC, 21);
    expect(w.dailyChanceOfRain, 20);
    expect(w.isFromCache, isFalse);
    expect(w.areaLabel, '埼玉県 草加市');
  });

  test('isRainy / needsUmbrella（降水確率高 or 雨）', () {
    expect(WeatherContext.fromJson(sample(rain: 70)).isRainy, isTrue);
    expect(WeatherContext.fromJson(sample(rain: 70)).needsUmbrella, isTrue);
    expect(WeatherContext.fromJson(sample(rain: 10)).isRainy, isFalse);

    const rainy = WeatherContext(conditionText: '雨', dailyChanceOfRain: 80);
    expect(rainy.isRainy, isTrue);
  });

  test('isHot / isCold / isHumid', () {
    const hot = WeatherContext(tempC: 30, maxTempC: 33);
    const cold = WeatherContext(tempC: 5, minTempC: 2);
    const humid = WeatherContext(tempC: 22, humidity: 85);
    expect(hot.isHot, isTrue);
    expect(cold.isCold, isTrue);
    expect(humid.isHumid, isTrue);
    expect(hot.isCold, isFalse);
  });

  test('toPromptContext に主要情報が含まれる', () {
    final p = WeatherContext.fromJson(sample()).toPromptContext();
    expect(p, contains('地域: 埼玉県草加市'));
    expect(p, contains('天気: 晴れ'));
    expect(p, contains('気温: 24℃'));
    expect(p, contains('降水確率: 20%'));
  });

  test('欠損JSONでもクラッシュせず null 安全', () {
    final w = WeatherContext.fromJson({'provider': 'weatherapi'});
    expect(w.tempC, isNull);
    expect(w.conditionText, isNull);
    expect(w.dailyChanceOfRain, isNull);
    // outfitHint は常に文字列を返す
    expect(w.outfitHint, isNotEmpty);
  });
}
