import 'app_design_theme.dart';

/// テーマごとの見た目差分（余白・角丸・文字サイズ・密度・影）。
/// 各画面はこの値を参照して数値をベタ書きしない（Phase 5.24）。
class DesignTokens {
  final double screenPadding;
  final double cardPadding;
  final double sectionGap;
  final double cardRadius;
  final double buttonRadius;
  final double dropdownHeight;
  final double listItemMinHeight;
  final double cardElevation;
  final double titleFontSize;
  final double bodyFontSize;
  final double smallFontSize;

  const DesignTokens({
    required this.screenPadding,
    required this.cardPadding,
    required this.sectionGap,
    required this.cardRadius,
    required this.buttonRadius,
    required this.dropdownHeight,
    required this.listItemMinHeight,
    required this.cardElevation,
    required this.titleFontSize,
    required this.bodyFontSize,
    required this.smallFontSize,
  });

  static const DesignTokens standard = DesignTokens(
    screenPadding: 20,
    cardPadding: 16,
    sectionGap: 16,
    cardRadius: 20,
    buttonRadius: 18,
    dropdownHeight: 48,
    listItemMinHeight: 96,
    cardElevation: 1,
    titleFontSize: 18,
    bodyFontSize: 14,
    smallFontSize: 12,
  );

  static const DesignTokens compact = DesignTokens(
    screenPadding: 14,
    cardPadding: 12,
    sectionGap: 10,
    cardRadius: 14,
    buttonRadius: 14,
    dropdownHeight: 42,
    listItemMinHeight: 76,
    cardElevation: 0,
    titleFontSize: 17,
    bodyFontSize: 13,
    smallFontSize: 11,
  );

  static const DesignTokens soft = DesignTokens(
    screenPadding: 24,
    cardPadding: 20,
    sectionGap: 20,
    cardRadius: 26,
    buttonRadius: 24,
    dropdownHeight: 52,
    listItemMinHeight: 108,
    cardElevation: 2,
    titleFontSize: 19,
    bodyFontSize: 14,
    smallFontSize: 12,
  );

  static DesignTokens forTheme(AppDesignTheme theme) {
    switch (theme) {
      case AppDesignTheme.compact:
        return compact;
      case AppDesignTheme.soft:
        return soft;
      // スキン（洋裁室/手帳/Rose）は余白・密度を standard と共有し、装飾のみ変える。
      case AppDesignTheme.standard:
      case AppDesignTheme.atelier:
      case AppDesignTheme.notebook:
      case AppDesignTheme.closettaRose:
        return standard;
    }
  }
}
