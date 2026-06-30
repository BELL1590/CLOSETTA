import 'package:flutter/material.dart';

import 'app_theme_color.dart';

/// テーマカラーごとの配色（Phase 5.24.1）。
/// 主要アクセント（primary 系・accent・枠線）を切り替える。背景は変えすぎない。
class ColorTokens {
  final Color primary;
  final Color primaryLight;
  final Color primaryDark;
  final Color accent;
  final Color background;
  final Color cardBackground;
  final Color border;
  final Color textMain;
  final Color textSubtle;

  const ColorTokens({
    required this.primary,
    required this.primaryLight,
    required this.primaryDark,
    required this.accent,
    required this.background,
    required this.cardBackground,
    required this.border,
    required this.textMain,
    required this.textSubtle,
  });

  // 文字色は全カラー共通（ブラウン系）で落ち着かせる。
  static const Color _textMain = Color(0xFF3B2F2A);
  static const Color _textSubtle = Color(0xFF7A6A64);
  static const Color _card = Color(0xFFFFFFFF);

  /// CLOSETTAピンク（既存 AppColors と一致）。
  static const ColorTokens closettaPink = ColorTokens(
    primary: Color(0xFFC98B7B),
    primaryLight: Color(0xFFE0B3A6),
    primaryDark: Color(0xFF9F665B),
    accent: Color(0xFFD9B8A8),
    background: Color(0xFFF8F2EE),
    cardBackground: _card,
    border: Color(0xFFE8D9D2),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens latteBeige = ColorTokens(
    primary: Color(0xFFC2A98B),
    primaryLight: Color(0xFFE3D2BB),
    primaryDark: Color(0xFF9C8160),
    accent: Color(0xFFD8C3A3),
    background: Color(0xFFF7F1E8),
    cardBackground: _card,
    border: Color(0xFFE7DCC9),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens mochaBrown = ColorTokens(
    primary: Color(0xFF8B6F5C),
    primaryLight: Color(0xFFB39B88),
    primaryDark: Color(0xFF6B5142),
    accent: Color(0xFFA98B73),
    background: Color(0xFFF3ECE4),
    cardBackground: _card,
    border: Color(0xFFD9C9BA),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens mint = ColorTokens(
    primary: Color(0xFF7FB7A6),
    primaryLight: Color(0xFFB3D8CD),
    primaryDark: Color(0xFF5A9485),
    accent: Color(0xFFA9D2C5),
    background: Color(0xFFF1F6F3),
    cardBackground: _card,
    border: Color(0xFFD2E4DD),
    textMain: _textMain,
    textSubtle: _textSubtle,
  );

  static const ColorTokens lavender = ColorTokens(
    primary: Color(0xFFA292C0),
    primaryLight: Color(0xFFC9BEDD),
    primaryDark: Color(0xFF7E6BA3),
    accent: Color(0xFFC3B8DA),
    background: Color(0xFFF4F1F8),
    cardBackground: _card,
    border: Color(0xFFDDD6E8),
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
