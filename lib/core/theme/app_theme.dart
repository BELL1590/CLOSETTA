import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'color_tokens.dart';

/// アプリ共通テーマ（やわらかい・丸角カード・余白多め）。
/// Phase 5.24.2：ColorTokens から構築し、テーマカラーを全体へ反映する。
class AppTheme {
  /// 後方互換（CLOSETTAピンク）。
  static ThemeData get light => fromTokens(ColorTokens.closettaPink);

  static ThemeData fromTokens(ColorTokens c) {
    final base = ThemeData.light(useMaterial3: true);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: c.primary,
      primary: c.primary,
      surface: c.cardBackground,
      brightness: Brightness.light,
    ).copyWith(secondary: c.accent, error: AppColors.warning);

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.background,
      primaryColor: c.primary,
      textTheme: base.textTheme.apply(
        bodyColor: c.textMain,
        displayColor: c.textMain,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textMain,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.textMain,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.primaryDark,
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: c.primary),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.primaryDark),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.inputBackground,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: c.surface,
        selectedColor: c.selectedBackground,
        side: BorderSide(color: c.border),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        labelStyle: TextStyle(color: c.textMain),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: c.surface,
        selectedItemColor: c.primaryDark,
        unselectedItemColor: c.textSubtle,
        type: BottomNavigationBarType.fixed,
        showUnselectedLabels: true,
        // 「クローゼット」が5タブでも1行に収まるようコンパクトに
        selectedLabelStyle: const TextStyle(
            fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: -0.6),
        unselectedLabelStyle:
            const TextStyle(fontSize: 11, letterSpacing: -0.6),
      ),
      dividerTheme: DividerThemeData(color: c.border, space: 1),
    );
  }
}
