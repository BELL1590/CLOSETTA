/// テーマカラー（Phase 5.24.1）。
/// レイアウトは standard 固定とし、ユーザーには「色」だけ選ばせる。
enum AppThemeColor {
  closettaPink,
  latteBeige,
  mochaBrown,
  mint,
  lavender;

  /// DB 保存値（snake_case）。
  String get value {
    switch (this) {
      case AppThemeColor.closettaPink:
        return 'closetta_pink';
      case AppThemeColor.latteBeige:
        return 'latte_beige';
      case AppThemeColor.mochaBrown:
        return 'mocha_brown';
      case AppThemeColor.mint:
        return 'mint';
      case AppThemeColor.lavender:
        return 'lavender';
    }
  }

  String get label {
    switch (this) {
      case AppThemeColor.closettaPink:
        return 'CLOSETTAピンク';
      case AppThemeColor.latteBeige:
        return 'ラテベージュ';
      case AppThemeColor.mochaBrown:
        return 'モカブラウン';
      case AppThemeColor.mint:
        return 'ミント';
      case AppThemeColor.lavender:
        return 'ラベンダー';
    }
  }

  String get description {
    switch (this) {
      case AppThemeColor.closettaPink:
        return '基本のくすみピンクカラー';
      case AppThemeColor.latteBeige:
        return 'やわらかいベージュ系';
      case AppThemeColor.mochaBrown:
        return '落ち着いたブラウン系';
      case AppThemeColor.mint:
        return 'すっきりしたグリーン系';
      case AppThemeColor.lavender:
        return 'やさしいパープル系';
    }
  }

  /// DB値・null・未知値から安全に変換する（未設定/未知は closettaPink）。
  static AppThemeColor fromValue(String? value) {
    switch (value) {
      case 'latte_beige':
        return AppThemeColor.latteBeige;
      case 'mocha_brown':
        return AppThemeColor.mochaBrown;
      case 'mint':
        return AppThemeColor.mint;
      case 'lavender':
        return AppThemeColor.lavender;
      case 'closetta_pink':
      default:
        return AppThemeColor.closettaPink;
    }
  }
}
