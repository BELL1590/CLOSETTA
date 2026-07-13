/// アプリ全体の見た目テーマ（Phase 5.24 / 5.29 / UI-1）。
/// - standard: 現行のくすみパステル×丸角
/// - atelier: 案A「洋裁室」— 生成り×ステッチ枠×下げ札（明朝見出し）
/// - notebook: 案C「クローゼット手帳」— 紙×インク太枠×シール調カード×蛍光マーカー
/// - closettaRose: 本命「CLOSETTA Rose」— アイボリー×くすみピンク×大きめ角丸×弱い影
/// compact / soft はレイアウト密度テーマの旧値（UI からは選択不可・互換のため温存）。
enum AppDesignTheme {
  standard,
  compact,
  soft,
  atelier,
  notebook,
  closettaRose;

  /// DB 保存値。
  String get value => name;

  String get label {
    switch (this) {
      case AppDesignTheme.standard:
        return 'スタンダード';
      case AppDesignTheme.compact:
        return 'コンパクト';
      case AppDesignTheme.soft:
        return 'ふんわり';
      case AppDesignTheme.atelier:
        return '洋裁室';
      case AppDesignTheme.notebook:
        return 'クローゼット手帳';
      case AppDesignTheme.closettaRose:
        return 'CLOSETTA Rose';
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
      case AppDesignTheme.atelier:
        return '生成りの布とステッチ、下げ札。お針子の道具箱のような佇まい';
      case AppDesignTheme.notebook:
        return '紙の手帳にシールを貼るように。インクの枠と蛍光マーカー';
      case AppDesignTheme.closettaRose:
        return 'やわらかなアイボリーと、くすみピンクを基調にしたデザイン';
    }
  }

  /// Settings の「デザイン」で選択できるスキン（compact/soft は出さない）。
  static const List<AppDesignTheme> selectable = [
    AppDesignTheme.standard,
    AppDesignTheme.atelier,
    AppDesignTheme.notebook,
    AppDesignTheme.closettaRose,
  ];

  /// DB値・null・未知値から安全に変換する（未設定/未知は standard）。
  static AppDesignTheme fromValue(String? value) {
    switch (value) {
      case 'compact':
        return AppDesignTheme.compact;
      case 'soft':
        return AppDesignTheme.soft;
      case 'atelier':
        return AppDesignTheme.atelier;
      case 'notebook':
        return AppDesignTheme.notebook;
      case 'closettaRose':
        return AppDesignTheme.closettaRose;
      case 'standard':
      default:
        return AppDesignTheme.standard;
    }
  }

  // ---- スキンの見た目パラメータ（Phase 5.29） ----
  // レイアウト・余白は DesignTokens（standard）を共有し、装飾だけを切り替える。

  /// カードの角丸。
  double get cardRadius {
    switch (this) {
      case AppDesignTheme.atelier:
        return 3;
      case AppDesignTheme.notebook:
        return 6;
      case AppDesignTheme.closettaRose:
        return 22;
      default:
        return 20;
    }
  }

  /// カード枠線の太さ。
  double get cardBorderWidth => this == AppDesignTheme.notebook ? 1.5 : 1;

  /// チップ・入力欄の角丸。
  double get chipRadius {
    switch (this) {
      case AppDesignTheme.atelier:
        return 4;
      case AppDesignTheme.notebook:
        return 6;
      case AppDesignTheme.closettaRose:
        return 12;
      default:
        return 20;
    }
  }

  double get inputRadius {
    switch (this) {
      case AppDesignTheme.atelier:
        return 4;
      case AppDesignTheme.notebook:
        return 6;
      case AppDesignTheme.closettaRose:
        return 16;
      default:
        return 14;
    }
  }

  /// CTA（Elevated/Outlined ボタン）の角丸。
  /// Rose は大きめ（24）、他スキンは従来の inputRadius+2 を維持。
  double get ctaRadius =>
      this == AppDesignTheme.closettaRose ? 24 : inputRadius + 2;

  /// 洋裁室：カード内側に躾糸のステッチ（破線）を描く。
  bool get hasStitch => this == AppDesignTheme.atelier;

  /// 手帳：シール調のオフセット硬影＋インク太枠。
  bool get hasHardShadow => this == AppDesignTheme.notebook;

  /// Rose：カードにごく弱いソフトシャドウ（強い黒影は使わない）。
  bool get hasSoftShadow => this == AppDesignTheme.closettaRose;

  /// 手帳：カード枠をインク色（textMain）にする。
  bool get inkBorder => this == AppDesignTheme.notebook;

  /// 洋裁室：見出し・ロゴを明朝にする。
  bool get serifDisplay => this == AppDesignTheme.atelier;

  /// 明朝のフォールバックスタック。
  static const List<String> serifFallback = [
    'Hiragino Mincho ProN',
    'Yu Mincho',
    'Noto Serif JP',
    'serif',
  ];
}
