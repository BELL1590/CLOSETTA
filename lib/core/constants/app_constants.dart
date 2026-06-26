/// アプリ共通の定数（仕様書 6 の各画面の選択肢に対応）
class AppConstants {
  // メインカテゴリ（ClosetScreen タブ / ItemForm）
  static const List<String> mainCategories = [
    'トップス',
    'ボトムス',
    'アウター',
    '靴',
    'バッグ',
    '小物',
    '雨具',
    '防寒具',
  ];

  // 小物扱いとみなすカテゴリ（HomeScreenの小物数集計用）
  static const List<String> accessoryCategories = [
    'バッグ',
    '小物',
    '雨具',
    '防寒具',
  ];

  // 季節
  static const List<String> seasons = ['春', '夏', '秋', '冬', 'オールシーズン'];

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

  // 目的（オンボーディング）
  static const List<String> usagePurposes = [
    '毎朝の服選びをラクにしたい',
    '買いすぎを防ぎたい',
    '着回しを増やしたい',
    'クローゼットを整理したい',
    '天気に合う服を知りたい',
  ];

  // 好きなスタイル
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

  // 気分（AIコーデ）
  static const List<String> moods = [
    'きれいめ',
    'カジュアル',
    'リラックス',
    'きちんと',
    '気分を上げたい',
  ];

  // 購入予定メモのステータス
  static const Map<String, String> purchaseMemoStatuses = {
    'considering': '検討中',
    'hold': '保留',
    'planned': '買う予定',
    'purchased': '購入済み',
    'skipped': '見送り',
  };

  // 共有カード種類
  static const Map<String, String> shareCardTypes = {
    'outfit': 'コーデ共有カード',
    'weather_outfit': '天気コーデカード',
    'diagnosis': 'クローゼット診断カード',
    'overspend': '買いすぎ防止カード',
    'cost': 'コスパ分析カード',
  };
}

/// Free 制限値（仕様書 12.1）。サーバー側と同値で UI 判定に使う。
class FreeLimits {
  static const int wardrobeItems = 30; // 服・小物登録
  static const int aiOutfitPerDay = 1; // AIコーデ提案
  static const int rewardPerDay = 3; // リワード追加
  static const int diagnosisPerMonth = 1; // 簡易診断
  static const int shoppingCheckPerMonth = 1; // 買い物前チェック
  static const int shareCardPerMonth = 3; // SNS共有カード
  static const int purchaseMemoPerMonth = 5; // 購入予定メモ
}
