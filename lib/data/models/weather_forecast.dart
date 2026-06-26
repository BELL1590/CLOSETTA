/// public.weather_forecasts に対応するモデル
class WeatherForecast {
  final String? areaLabel;
  final String? weatherLabel;
  final double? temperature;
  final double? tempMax;
  final double? tempMin;
  final double? precipitationProbability;
  final double? humidity;
  final double? windSpeed;
  final double? uvIndex;

  const WeatherForecast({
    this.areaLabel,
    this.weatherLabel,
    this.temperature,
    this.tempMax,
    this.tempMin,
    this.precipitationProbability,
    this.humidity,
    this.windSpeed,
    this.uvIndex,
  });

  bool get isRain =>
      (precipitationProbability ?? 0) >= 50 ||
      (weatherLabel ?? '').contains('雨');

  static double? _toD(dynamic v) => (v is num) ? v.toDouble() : null;

  factory WeatherForecast.fromMap(Map<String, dynamic> map) {
    return WeatherForecast(
      areaLabel: map['area_label'] as String?,
      weatherLabel: map['weather_label'] as String?,
      temperature: _toD(map['temperature']),
      tempMax: _toD(map['temp_max']),
      tempMin: _toD(map['temp_min']),
      precipitationProbability: _toD(map['precipitation_probability']),
      humidity: _toD(map['humidity']),
      windSpeed: _toD(map['wind_speed']),
      uvIndex: _toD(map['uv_index']),
    );
  }

  /// AI服装メモ簡易版（天気APIが返らない時のフォールバック表示用）
  String get clothingHint {
    if (isRain) {
      return '今日は雨の可能性があります。濡れにくい靴と折りたたみ傘があると安心です。';
    }
    final t = temperature ?? tempMax ?? 20;
    if (t >= 28) return '暑くなりそうです。通気性のよい服とUV対策がおすすめです。';
    if (t <= 10) return '冷え込みそうです。防寒小物を足すと安心です。';
    return '過ごしやすい一日になりそうです。気温に合わせて軽く調整しましょう。';
  }

  /// モックデータ（UI確認・天気未設定時）
  factory WeatherForecast.mock() => const WeatherForecast(
        areaLabel: '草加市',
        weatherLabel: 'くもり時々雨',
        temperature: 24,
        tempMax: 27,
        tempMin: 20,
        precipitationProbability: 60,
      );
}
