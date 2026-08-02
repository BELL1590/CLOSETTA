import 'package:flutter/material.dart';

import 'closetta_brand.dart';

/// 画面が参照する配色トークン（Phase UI-1 で**1種類に固定**）。
///
/// ユーザーによるテーマ・アクセントカラーの変更は行わない。
/// 値はすべて [ClosettaBrand] の固定パレットから導出する。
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

  /// CLOSETTA 固定ブランド配色（唯一の配色）。
  static const ColorTokens brand = ColorTokens(
    primary: ClosettaBrand.primary,
    primaryLight: ClosettaBrand.primarySoft,
    primaryDark: Color(0xFF9E566A),
    accent: ClosettaBrand.weatherAccent,
    background: ClosettaBrand.background,
    cardBackground: ClosettaBrand.surface,
    surface: ClosettaBrand.surface,
    surfaceSoft: ClosettaBrand.secondarySurface,
    inputBackground: ClosettaBrand.surface,
    border: ClosettaBrand.border,
    selectedBorder: ClosettaBrand.primary,
    selectedBackground: ClosettaBrand.primarySoft,
    textMain: ClosettaBrand.textPrimary,
    textSubtle: ClosettaBrand.textSecondary,
  );
}
