/// 市区町村の位置（代表点）。天気API（WeatherAPI.com）の q=lat,lon に使う。
///
/// 代表点は市区町村役場相当の位置（メッシュ重心）を使用。
/// 政令指定都市は「市単位」（全行政区の重心）、東京都は23特別区を区単位、
/// 町村は町役場・村役場相当。出典は japan_municipalities.dart 冒頭コメント参照。
class MunicipalityLocation {
  final String prefecture;
  final String city;
  final String? code; // 全国地方公共団体コード（5桁）
  final double lat;
  final double lon;

  const MunicipalityLocation({
    required this.prefecture,
    required this.city,
    required this.code,
    required this.lat,
    required this.lon,
  });
}
