/// 実天気（WeatherAPI.com / get-weather Edge Function）の正規化済みコンテキスト。
/// Home 表示と将来の AIコーデ提案（toPromptContext）の両方に使う。
class WeatherContext {
  final String provider;
  final String? prefecture;
  final String? city;
  final String? locationName;

  // current
  final double? tempC;
  final double? feelslikeC;
  final String? conditionText;
  final String? conditionIcon;
  final int? conditionCode;
  final int? humidity;
  final double? precipMm;
  final double? windKph;
  final double? uv;
  final bool? isDay;

  // today（forecast）
  final double? maxTempC;
  final double? minTempC;
  final int? dailyChanceOfRain;

  // 代表点（lat/lon）・市区町村コード
  final double? weatherLat;
  final double? weatherLon;
  final String? municipalityCode;

  final DateTime? observedAt;
  final DateTime? fetchedAt;
  final DateTime? expiresAt;
  final bool isFromCache;

  /// 3時間超〜24時間以内の直近キャッシュ（外部API失敗時のフォールバック）。
  /// isFromCache=true でも通常キャッシュ（isStale=false）とは区別する（PROD-1A）。
  final bool isStale;

  const WeatherContext({
    this.provider = 'weatherapi',
    this.prefecture,
    this.city,
    this.locationName,
    this.weatherLat,
    this.weatherLon,
    this.municipalityCode,
    this.tempC,
    this.feelslikeC,
    this.conditionText,
    this.conditionIcon,
    this.conditionCode,
    this.humidity,
    this.precipMm,
    this.windKph,
    this.uv,
    this.isDay,
    this.maxTempC,
    this.minTempC,
    this.dailyChanceOfRain,
    this.observedAt,
    this.fetchedAt,
    this.expiresAt,
    this.isFromCache = false,
    this.isStale = false,
  });

  // ---- 表示・AI判定用の便利メソッド ----

  bool get isRainy =>
      (dailyChanceOfRain ?? 0) >= 50 ||
      (precipMm ?? 0) > 0 ||
      (conditionText ?? '').contains('雨');

  bool get isHot => (tempC ?? maxTempC ?? 20) >= 28 || (maxTempC ?? 0) >= 30;

  bool get isCold => (tempC ?? minTempC ?? 20) <= 10 || (minTempC ?? 99) <= 8;

  bool get isHumid => (humidity ?? 0) >= 70;

  bool get needsUmbrella => isRainy || (dailyChanceOfRain ?? 0) >= 50;

  /// 軽い服装ヒント（フォールバック表示・AI不在時）。
  String get outfitHint {
    if (needsUmbrella) {
      return '雨の可能性があります。濡れにくい靴と折りたたみ傘があると安心です。';
    }
    if (isHot) return '暑くなりそうです。通気性のよい服とUV対策がおすすめです。';
    if (isCold) return '冷え込みそうです。羽織りや防寒小物を足すと安心です。';
    if (isHumid) return '湿度が高めです。汗をかいても快適な素材がおすすめです。';
    return '過ごしやすい一日になりそうです。気温に合わせて軽く調整しましょう。';
  }

  String get areaLabel {
    if (city != null && city!.isNotEmpty) {
      return [prefecture, city]
          .where((e) => e != null && e.isNotEmpty)
          .join(' ');
    }
    return locationName ?? prefecture ?? '地域未設定';
  }

  /// AIコーデ提案へ渡す天気コンテキスト文字列。
  String toPromptContext() {
    final lines = <String>[
      '地域: ${[
        prefecture,
        city
      ].where((e) => e != null && e.isNotEmpty).join('')}',
      if (conditionText != null) '天気: $conditionText',
      if (tempC != null) '気温: ${tempC!.round()}℃',
      if (feelslikeC != null) '体感: ${feelslikeC!.round()}℃',
      if (maxTempC != null && minTempC != null)
        '最高/最低: ${maxTempC!.round()}℃ / ${minTempC!.round()}℃',
      if (dailyChanceOfRain != null) '降水確率: $dailyChanceOfRain%',
      if (humidity != null) '湿度: $humidity%',
    ];
    return lines.join('\n');
  }

  static double? _toD(dynamic v) => (v is num) ? v.toDouble() : null;
  static int? _toI(dynamic v) =>
      (v is num) ? v.toInt() : (v is String ? int.tryParse(v) : null);
  static DateTime? _toDt(dynamic v) =>
      (v is String) ? DateTime.tryParse(v) : null;

  /// get-weather Edge Function の正規化済みJSONから生成（§9）。
  factory WeatherContext.fromJson(Map<String, dynamic> json) {
    final current = (json['current'] is Map)
        ? Map<String, dynamic>.from(json['current'] as Map)
        : const <String, dynamic>{};
    final today = (json['today'] is Map)
        ? Map<String, dynamic>.from(json['today'] as Map)
        : const <String, dynamic>{};
    return WeatherContext(
      provider: (json['provider'] as String?) ?? 'weatherapi',
      prefecture: json['prefecture'] as String?,
      city: json['city'] as String?,
      locationName: json['locationName'] as String?,
      weatherLat: _toD(json['weatherLat']),
      weatherLon: _toD(json['weatherLon']),
      municipalityCode: json['municipalityCode'] as String?,
      tempC: _toD(current['tempC']),
      feelslikeC: _toD(current['feelslikeC']),
      conditionText: current['conditionText'] as String?,
      conditionIcon: current['conditionIcon'] as String?,
      conditionCode: _toI(current['conditionCode']),
      humidity: _toI(current['humidity']),
      precipMm: _toD(current['precipMm']),
      windKph: _toD(current['windKph']),
      uv: _toD(current['uv']),
      isDay: current['isDay'] is bool
          ? current['isDay'] as bool
          : (_toI(current['isDay']) == 1 ? true : null),
      maxTempC: _toD(today['maxTempC']),
      minTempC: _toD(today['minTempC']),
      dailyChanceOfRain: _toI(today['dailyChanceOfRain']),
      observedAt: _toDt(json['observedAt']),
      fetchedAt: _toDt(json['fetchedAt']),
      expiresAt: _toDt(json['expiresAt']),
      isFromCache: json['isFromCache'] == true,
      isStale: json['isStale'] == true,
    );
  }
}
