/// アプリ全体の汎用定数
class AppConstants {
  static const String appName = 'CLOSETTA';
  static const String appNameJa = 'クローゼッタ';
  static const String appVersion = '1.0.0';

  // オンボーディング：目的
  static const List<String> usagePurposes = [
    '毎朝の服選びをラクにしたい',
    '買いすぎを防ぎたい',
    '着回しを増やしたい',
    'クローゼットを整理したい',
    '天気に合う服を知りたい',
  ];

  // オンボーディング：好きなスタイル
  static const List<String> stylePreferences = [
    'きれいめ',
    'カジュアル',
    'シンプル',
    'モード',
    'ストリート',
    'フェミニン',
    '古着',
    'オフィス',
  ];

  // シーン
  static const List<String> scenes = [
    '通勤',
    '通学',
    '休日',
    'デート',
    '旅行',
    '面接',
    'イベント',
  ];

  // 気分（AIコーデ）
  static const List<String> moods = [
    'きれいめ',
    'カジュアル',
    'リラックス',
    'きちんと',
    '気分を上げたい',
  ];

  // 季節
  static const List<String> seasons = ['春', '夏', '秋', '冬', 'オールシーズン'];

  // 新品/中古
  static const List<String> conditions = ['新品', '中古'];
}
