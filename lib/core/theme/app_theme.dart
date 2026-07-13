import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_design_theme.dart';
import 'color_tokens.dart';

/// アプリ共通テーマ（やわらかい・丸角カード・余白多め）。
/// Phase 5.24.2：ColorTokens から構築し、テーマカラーを全体へ反映する。
/// Phase 5.29：デザインスキン（洋裁室/手帳）で角丸・枠線・見出し書体を切り替える。
class AppTheme {
  /// 後方互換（CLOSETTAピンク × スタンダード）。
  static ThemeData get light => fromTokens(ColorTokens.closettaPink);

  static ThemeData fromTokens(
    ColorTokens c, [
    AppDesignTheme skin = AppDesignTheme.standard,
  ]) {
    final base = ThemeData.light(useMaterial3: true);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: c.primary,
      primary: c.primary,
      surface: c.cardBackground,
      brightness: Brightness.light,
    ).copyWith(secondary: c.accent, error: AppColors.warning);

    // 手帳スキンはカード枠をインク色に、洋裁室/標準はトークンの枠色に。
    final cardBorderColor = skin.inkBorder ? c.textMain : c.border;
    // 洋裁室の見出しは明朝（端末内フォールバック）。
    final serifFamily =
        skin.serifDisplay ? AppDesignTheme.serifFallback.first : null;
    final serifFallback =
        skin.serifDisplay ? AppDesignTheme.serifFallback.sublist(1) : null;

    final textTheme = base.textTheme.apply(
      bodyColor: c.textMain,
      displayColor: c.textMain,
    );

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.background,
      primaryColor: c.primary,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textMain,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.textMain,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          fontFamily: serifFamily,
          fontFamilyFallback: serifFallback,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(skin.cardRadius),
          side: BorderSide(
            color: cardBorderColor,
            width: skin.cardBorderWidth,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(skin.ctaRadius)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.primaryDark,
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: c.primary),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(skin.ctaRadius)),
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
          borderRadius: BorderRadius.circular(skin.inputRadius),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(skin.inputRadius),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(skin.inputRadius),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: c.surface,
        selectedColor: c.selectedBackground,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(skin.chipRadius)),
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
      dialogTheme: DialogThemeData(
        backgroundColor: c.cardBackground,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(skin.cardRadius + 4)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(skin.cardRadius + 4)),
        ),
      ),
    );
  }
}
