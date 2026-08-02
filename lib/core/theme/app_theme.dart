import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'closetta_brand.dart';
import 'color_tokens.dart';
import 'design_tokens.dart';

/// CLOSETTA 専用の固定ライトテーマ（Phase UI-1 §3）。
///
/// テーマは1種類のみ。ユーザーによる配色変更・ライト/ダーク切替は行わない。
/// 角丸基準: 小さい部品 10〜12 / 入力欄・チップ 14〜18 / カード 20〜24 /
/// ボタン ピル / モーダル 24〜28。
class AppTheme {
  static const ColorTokens _c = ColorTokens.brand;
  static const DesignTokens _d = DesignTokens.brand;

  /// アプリ唯一のテーマ。
  static ThemeData get light => build();

  static ThemeData build() {
    final base = ThemeData.light(useMaterial3: true);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _c.primary,
      primary: _c.primary,
      surface: _c.surface,
      brightness: Brightness.light,
    ).copyWith(secondary: _c.accent, error: AppColors.warning);

    final textTheme = base.textTheme
        .apply(bodyColor: _c.textMain, displayColor: _c.textMain)
        .copyWith(
          titleLarge: base.textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800, color: _c.textMain),
          titleMedium: base.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700, color: _c.textMain),
          bodyMedium: base.textTheme.bodyMedium
              ?.copyWith(height: 1.6, color: _c.textMain),
          bodySmall: base.textTheme.bodySmall
              ?.copyWith(height: 1.5, color: _c.textSubtle),
        );

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: _c.background,
      canvasColor: _c.background,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        // 背景と自然につながる（境界を作らない・§5.1）
        backgroundColor: _c.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _c.textMain,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: _c.textMain,
        ),
      ),
      cardTheme: CardThemeData(
        color: _c.cardBackground,
        surfaceTintColor: Colors.transparent,
        elevation: _d.cardElevation,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_d.cardRadius),
          side: BorderSide(color: _c.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: _c.inputBackground,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: TextStyle(color: _c.textSubtle),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
          borderSide: BorderSide(color: _c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
          borderSide: BorderSide(color: _c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
          borderSide: BorderSide(color: _c.primary, width: 1.6),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
          borderSide: const BorderSide(color: ClosettaBrand.disabled),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _c.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: ClosettaBrand.disabled,
          minimumSize: const Size.fromHeight(52),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _c.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: ClosettaBrand.disabled,
          disabledForegroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _c.primaryDark,
          backgroundColor: _c.surfaceSoft,
          side: BorderSide(color: _c.border),
          minimumSize: const Size.fromHeight(48),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: _c.primaryDark),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: _c.surface,
        selectedColor: _c.selectedBackground,
        side: BorderSide(color: _c.border),
        labelStyle: TextStyle(fontSize: 13, color: _c.textMain),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: _c.surface,
        selectedItemColor: _c.primary,
        unselectedItemColor: _c.textSubtle,
        selectedLabelStyle:
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontSize: 11),
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: _c.surface,
        indicatorColor: _c.selectedBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: _c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.modalRadius),
        ),
      ),
      // DatePicker も固定ブランドで表示する（端末テーマへ切り替わらない・UI-6）。
      datePickerTheme: DatePickerThemeData(
        backgroundColor: _c.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: _c.primary,
        headerForegroundColor: Colors.white,
        todayForegroundColor: WidgetStatePropertyAll(_c.primary),
        todayBorder: BorderSide(color: _c.primary),
        dayForegroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : _c.textMain,
        ),
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? _c.primary
              : Colors.transparent,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.modalRadius),
        ),
      ),
      // TimePicker も固定ブランドで表示する（通知時刻・おやすみ時間・UI-7 §13）。
      // 12/24時間表記は端末・ロケールの標準に従う（独自 Picker は作らない）。
      timePickerTheme: TimePickerThemeData(
        backgroundColor: _c.surface,
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? ClosettaBrand.primarySoft
              : _c.surfaceSoft,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? _c.primary : _c.textMain,
        ),
        dayPeriodColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? ClosettaBrand.primarySoft
              : Colors.transparent,
        ),
        dayPeriodTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? _c.primary
              : _c.textSubtle,
        ),
        dialBackgroundColor: _c.surfaceSoft,
        dialHandColor: _c.primary,
        dialTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : _c.textMain,
        ),
        entryModeIconColor: _c.textSubtle,
        helpTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _c.textSubtle,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.modalRadius),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: _c.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(DesignTokens.modalRadius)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: _c.textMain,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
        ),
      ),
      dividerTheme: DividerThemeData(color: _c.border, thickness: 1, space: 1),
    );
  }
}
