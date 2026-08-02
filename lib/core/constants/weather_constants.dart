/// 天気・天候タグ関連の定数
class WeatherConstants {
  // 天候適性タグ（ItemForm のスイッチ群）
  static const String waterproof = '防水';
  static const String warm = '防寒';
  static const String breathable = '通気';
  static const String uvProtection = 'UV対策';
  static const String travelFriendly = '旅行向き';
  static const String commuteFriendly = '通勤向き';

  static const List<String> allTags = [
    waterproof,
    warm,
    breathable,
    uvProtection,
    travelFriendly,
    commuteFriendly,
  ];

  // 雨判定の降水確率しきい値（%）
  static const double rainThreshold = 50;

  // 都道府県（地域設定）
  static const List<String> prefectures = [
    '北海道',
    '青森県',
    '岩手県',
    '宮城県',
    '秋田県',
    '山形県',
    '福島県',
    '茨城県',
    '栃木県',
    '群馬県',
    '埼玉県',
    '千葉県',
    '東京都',
    '神奈川県',
    '新潟県',
    '富山県',
    '石川県',
    '福井県',
    '山梨県',
    '長野県',
    '岐阜県',
    '静岡県',
    '愛知県',
    '三重県',
    '滋賀県',
    '京都府',
    '大阪府',
    '兵庫県',
    '奈良県',
    '和歌山県',
    '鳥取県',
    '島根県',
    '岡山県',
    '広島県',
    '山口県',
    '徳島県',
    '香川県',
    '愛媛県',
    '高知県',
    '福岡県',
    '佐賀県',
    '長崎県',
    '熊本県',
    '大分県',
    '宮崎県',
    '鹿児島県',
    '沖縄県',
  ];

  /// 県庁所在地相当の代表緯度経度（天気取得のフォールバック）
  static const Map<String, ({double lat, double lon})> prefectureLatLon = {
    '北海道': (lat: 43.064, lon: 141.347),
    '東京都': (lat: 35.689, lon: 139.692),
    '埼玉県': (lat: 35.857, lon: 139.649),
    '千葉県': (lat: 35.605, lon: 140.123),
    '神奈川県': (lat: 35.448, lon: 139.643),
    '愛知県': (lat: 35.180, lon: 136.907),
    '大阪府': (lat: 34.686, lon: 135.520),
    '京都府': (lat: 35.021, lon: 135.756),
    '兵庫県': (lat: 34.691, lon: 135.183),
    '福岡県': (lat: 33.607, lon: 130.418),
    '沖縄県': (lat: 26.212, lon: 127.681),
  };

  static ({double lat, double lon}) latLonFor(String prefecture) =>
      prefectureLatLon[prefecture] ?? const (lat: 35.689, lon: 139.692);
}
