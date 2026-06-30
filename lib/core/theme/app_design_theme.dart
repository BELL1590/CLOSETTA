/// アプリ全体の見た目（密度・余白・角丸・文字サイズ）テーマ（Phase 5.24）。
/// 画面構成そのものは変えず、DesignTokens の差分で見た目を切り替える。
enum AppDesignTheme {
  standard,
  compact,
  soft;

  /// DB 保存値（'standard' | 'compact' | 'soft'）。
  String get value => name;

  String get label {
    switch (this) {
      case AppDesignTheme.standard:
        return 'スタンダード';
      case AppDesignTheme.compact:
        return 'コンパクト';
      case AppDesignTheme.soft:
        return 'ふんわり';
    }
  }

  String get description {
    switch (this) {
      case AppDesignTheme.standard:
        return 'CLOSETTAの基本デザイン';
      case AppDesignTheme.compact:
        return '余白を抑えて、一覧を見やすくします';
      case AppDesignTheme.soft:
        return '余白と丸みを増やした、やわらかいデザイン';
    }
  }

  /// DB値・null・未知値から安全に変換する（未設定/未知は standard）。
  static AppDesignTheme fromValue(String? value) {
    switch (value) {
      case 'compact':
        return AppDesignTheme.compact;
      case 'soft':
        return AppDesignTheme.soft;
      case 'standard':
      default:
        return AppDesignTheme.standard;
    }
  }
}
