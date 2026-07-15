import 'package:flutter/material.dart';

import 'app_design_theme.dart';
import 'app_theme_color.dart';

/// テーマカラーごとの配色（Phase 5.24.1 / 5.24.2）。
/// 背景は薄く色味を変え、カードは白〜アイボリーで読みやすさを維持する。
class ColorTokens {
  final Color primary;
  final Color primaryLight;
  final Color primaryDark;
  final Color accent;

  final Color background;
  final Color cardBackground;
  final Color surface;
  final Color surfaceSoft;
  final Color inputBackground;

  final Color border;
  final Color selectedBorder;
  final Color selectedBackground;

  final Color textMain;
  final Color textSubtle;

  const ColorTokens({
    required this.primary,
    required this.primaryLight,
    required this.primaryDark,
    required this.accent,
    required this.background,
    required this.cardBackground,
    required this.surface,
    required this.surfaceSoft,
    required this.inputBackground,
    required this.border,
    required this.selectedBorder,
    required this.selectedBackground,
    required this.textMain,
    required this.textSubtle,
  });

  // 文字色・カード地色は全カラー共通（読みやすさ優先）。
  static const Color _textMain = Color(0xFF3B2F2A);
  static const Color _textSubtle = Color(0xFF7A6A64);
  static const Color _white = Color(0xFFFFFFFF);

  /// CLOSETTAピンク（既存 AppColors と一致）。
  static const ColorTokens closettaPink = ColorTokens(
    primary: Color(0xFFC98B7B),
    primaryLight: Color(0xFFE0B3A6),
    primaryDark: Color(0xFF9F665B),
    accent: Color(0xFFD9B8A8),
    background: Color(0xFFF8F2EE),
    cardBackground: _white,
    surface: _white,
    surfaceSoft: Color(0xFFF3E9E3),
    inputBackground: _white,
    border: Color(0xFFE8D9D2),
    selectedBorder: Color(0xFFC98B7B),
    selectedBackground: Color(0xFFF6E7E1),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens latteBeige = ColorTokens(
    primary: Color(0xFFC2A98B),
    primaryLight: Color(0xFFE3D2BB),
    primaryDark: Color(0xFF9C8160),
    accent: Color(0xFFD8C3A3),
    background: Color(0xFFF7F1E8),
    cardBackground: _white,
    surface: _white,
    surfaceSoft: Color(0xFFF1E9DA),
    inputBackground: _white,
    border: Color(0xFFE7DCC9),
    selectedBorder: Color(0xFFC2A98B),
    selectedBackground: Color(0xFFF3EBDD),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens mochaBrown = ColorTokens(
    primary: Color(0xFF8B6F5C),
    primaryLight: Color(0xFFB39B88),
    primaryDark: Color(0xFF6B5142),
    accent: Color(0xFFA98B73),
    background: Color(0xFFF3ECE4),
    cardBackground: _white,
    surface: _white,
    surfaceSoft: Color(0xFFEDE3D9),
    inputBackground: _white,
    border: Color(0xFFD9C9BA),
    selectedBorder: Color(0xFF8B6F5C),
    selectedBackground: Color(0xFFEDE2D7),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens mint = ColorTokens(
    primary: Color(0xFF7FB7A6),
    primaryLight: Color(0xFFB3D8CD),
    primaryDark: Color(0xFF5A9485),
    accent: Color(0xFFA9D2C5),
    background: Color(0xFFEFF6F3),
    cardBackground: _white,
    surface: _white,
    surfaceSoft: Color(0xFFE6F1EC),
    inputBackground: _white,
    border: Color(0xFFD2E4DD),
    selectedBorder: Color(0xFF7FB7A6),
    selectedBackground: Color(0xFFE3F1EB),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens lavender = ColorTokens(
    primary: Color(0xFFA292C0),
    primaryLight: Color(0xFFC9BEDD),
    primaryDark: Color(0xFF7E6BA3),
    accent: Color(0xFFC3B8DA),
    background: Color(0xFFF3F0F8),
    cardBackground: _white,
    surface: _white,
    surfaceSoft: Color(0xFFEDE8F4),
    inputBackground: _white,
    border: Color(0xFFDDD6E8),
    selectedBorder: Color(0xFFA292C0),
    selectedBackground: Color(0xFFEBE5F4),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static ColorTokens forColor(AppThemeColor color) {
    switch (color) {
      case AppThemeColor.closettaPink:
        return closettaPink;
      case AppThemeColor.latteBeige:
        return latteBeige;
      case AppThemeColor.mochaBrown:
        return mochaBrown;
      case AppThemeColor.mint:
        return mint;
      case AppThemeColor.lavender:
        return lavender;
    }
  }

  // ---- デザインスキン合成（Phase 5.29） ----
  // スキンは「地の色（背景・カード・枠・文字）」を持ち、
  // アクセント（primary系）はテーマカラー選択に従う。
  // 洋裁室＝「糸の色替え」、手帳＝「インクの色替え」という位置づけ。

  /// 案A 洋裁室：生成りの布・ステッチ色の枠・スミ茶の文字。
  ColorTokens _atelier() => ColorTokens(
        primary: primary,
        primaryLight: primaryLight,
        primaryDark: primaryDark,
        accent: accent,
        background: const Color(0xFFF7F4EC), // 生成り
        cardBackground: const Color(0xFFFFFFFF),
        surface: const Color(0xFFFFFFFF),
        surfaceSoft: const Color(0xFFF1EBDD),
        inputBackground: const Color(0xFFFFFDF8),
        border: const Color(0xFFC9BFAF), // ステッチ
        selectedBorder: primary,
        selectedBackground: selectedBackground,
        textMain: const Color(0xFF3A322A), // スミ茶
        textSubtle: const Color(0xFF8A8172),
      );

  /// 案C 手帳：紙・インクの太枠・蛍光マーカーの選択色。
  ColorTokens _notebook() => ColorTokens(
        primary: primary,
        primaryLight: primaryLight,
        primaryDark: primaryDark,
        accent: accent,
        background: const Color(0xFFFCFBF4), // 紙
        cardBackground: const Color(0xFFFFFFFF),
        surface: const Color(0xFFFFFFFF),
        surfaceSoft: const Color(0xFFF6F3E7),
        inputBackground: const Color(0xFFFFFFFF),
        border: const Color(0xFF33302B), // インク
        selectedBorder: const Color(0xFF33302B),
        selectedBackground: const Color(0xFFF6E7A0), // 蛍光マーカー
        textMain: const Color(0xFF33302B),
        textSubtle: const Color(0xFF7D776B),
      );

  // CLOSETTA Rose の固定アクセント（くすみローズ）。
  // 他スキンと違い、テーマカラー選択には追従しない（Phase UI-4 補正）。
  // ミント等を選んでも地色（アイボリー×くすみピンク）と衝突しないよう、
  // primary 系は常にローズで統一する。
  static const Color _rosePrimary = Color(0xFFC97F86);
  static const Color _rosePrimaryLight = Color(0xFFE1B4B8);
  static const Color _rosePrimaryDark = Color(0xFFA85F66);
  static const Color _roseAccent = Color(0xFFD7A2A6);

  /// CLOSETTA Rose（Phase UI-1 / UI-4補正）：やわらかなアイボリー×くすみローズ。
  /// primary系はテーマカラーに追従せず、常にローズで統一する（違和感防止）。
  ColorTokens _rose() => const ColorTokens(
        primary: _rosePrimary,
        primaryLight: _rosePrimaryLight,
        primaryDark: _rosePrimaryDark,
        accent: _roseAccent,
        background: Color(0xFFFFFAF6), // アイボリー
        cardBackground: Color(0xFFFFFFFF),
        surface: Color(0xFFFFFFFF),
        surfaceSoft: Color(0xFFF9F0EB),
        inputBackground: Color(0xFFFFFFFF),
        border: Color(0xFFE9D8D1),
        selectedBorder: _rosePrimary,
        selectedBackground: Color(0xFFF3D6D4), // くすみピンク（弱い装飾）
        textMain: Color(0xFF3E302C), // ダークブラウン
        textSubtle: Color(0xFF75645E),
      );

  /// テーマカラー × スキン の最終トークン。
  static ColorTokens forTheme(AppThemeColor color, AppDesignTheme skin) {
    final base = forColor(color);
    switch (skin) {
      case AppDesignTheme.atelier:
        return base._atelier();
      case AppDesignTheme.notebook:
        return base._notebook();
      case AppDesignTheme.closettaRose:
        return base._rose();
      default:
        return base;
    }
  }
}
