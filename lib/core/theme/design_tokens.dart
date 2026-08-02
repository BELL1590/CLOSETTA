/// 余白・角丸などの寸法トークン（Phase UI-1 で**1種類に固定**）。
///
/// 角丸基準（§3）: 小さい部品 10〜12 / 入力欄・チップ 14〜18 /
/// カード 20〜24 / ボタン ピル / モーダル 24〜28。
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

  /// CLOSETTA 固定寸法（余白は広め・カードは大きな角丸）。
  static const DesignTokens brand = DesignTokens(
    screenPadding: 20,
    cardPadding: 20,
    sectionGap: 24,
    cardRadius: 22,
    buttonRadius: 999,
    dropdownHeight: 52,
    listItemMinHeight: 52,
    cardElevation: 0,
    titleFontSize: 20,
    bodyFontSize: 14,
    smallFontSize: 12,
  );

  /// 小さな部品（チップ・入力欄）の角丸。
  static const double chipRadius = 16;
  static const double smallRadius = 12;
  static const double modalRadius = 26;
}
