import '../../core/constants/weather_constants.dart';

/// public.weather_forecasts に対応する天気モデル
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
      (precipitationProbability ?? 0) >= WeatherConstants.rainThreshold ||
      (weatherLabel ?? '').contains('雨');

  bool get isHot => (temperature ?? tempMax ?? 20) >= 28;
  bool get isCold => (temperature ?? tempMin ?? 20) <= 10;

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

  factory WeatherForecast.fromJson(Map<String, dynamic> json) =>
      WeatherForecast.fromMap(json);

  Map<String, dynamic> toJson() => {
        'area_label': areaLabel,
        'weather_label': weatherLabel,
        'temperature': temperature,
        'temp_max': tempMax,
        'temp_min': tempMin,
        'precipitation_probability': precipitationProbability,
        'humidity': humidity,
        'wind_speed': windSpeed,
        'uv_index': uvIndex,
      };

  /// AI服装メモの簡易版（天気APIが無いときのフォールバック表示）
  String get clothingHint {
    if (isRain) {
      return '今日は雨の可能性があります。濡れにくい靴と折りたたみ傘があると安心です。';
    }
    if (isHot) return '暑くなりそうです。通気性のよい服とUV対策がおすすめです。';
    if (isCold) return '冷え込みそうです。防寒小物を足すと安心です。';
    return '過ごしやすい一日になりそうです。気温に合わせて軽く調整しましょう。';
  }
}
