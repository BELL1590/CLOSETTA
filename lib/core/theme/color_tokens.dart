import 'package:flutter/material.dart';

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
}
