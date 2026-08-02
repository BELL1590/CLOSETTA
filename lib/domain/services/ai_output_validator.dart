import '../../data/models/ai_suggestion.dart';
import '../../data/models/wardrobe_item.dart';

/// AI出力の検証結果
class AiValidationResult {
  final bool isValid;
  final List<String> errors;
  const AiValidationResult(this.isValid, this.errors);
}

/// AIコーデ出力をFlutter側でも検証する（サーバー検証の二重化・§7）。
class AiOutputValidator {
  /// 禁止ワード（体型・容姿否定 / 購入煽り / 販売・買取系）
  static const List<String> bannedWords = [
    'amazon',
    '楽天',
    'yahoo',
    'zozo',
    'メルカリ',
    'ラクマ',
    '購入はこちら',
    '買いましょう',
    '絶対買うべき',
    '買うべき',
    '似合いません',
    '似合わない',
    '太って見える',
    '老けて見える',
    '顔色が悪い',
    '出品',
    '販売',
    '査定',
    '買取',
  ];

  /// URL / 外部リンクらしき断片
  static const List<String> urlFragments = [
    'http://',
    'https://',
    'www.',
    '.com',
    '.jp',
  ];

  /// 文字列に禁止表現・URL・ECワードが含まれるか
  static bool hasForbiddenText(String text) {
    final lower = text.toLowerCase();
    if (urlFragments.any((u) => lower.contains(u))) return true;
    if (bannedWords.any((w) => lower.contains(w.toLowerCase()))) return true;
    return false;
  }

  /// AIコーデ結果を検証する（§7.2）。
  static AiValidationResult validateOutfit(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final errors = <String>[];
    final ownedIds = ownedItems.map((e) => e.id).toSet();

    if (result.outfitTitle.trim().isEmpty) errors.add('outfit_title がありません');
    if (result.weatherSummary.trim().isEmpty) {
      errors.add('weather_summary がありません');
    }
    if (result.weatherPoint.trim().isEmpty) errors.add('weather_point がありません');
    if (result.styleComment.trim().isEmpty) errors.add('style_comment がありません');
    // caution は空でも許容（注意点が無いケース）
    if (result.items.isEmpty) errors.add('items が空です');
    if (result.score < 0 || result.score > 100) {
      errors.add('score が範囲外です（0〜100）');
    }
    for (final it in result.items) {
      if (!ownedIds.contains(it.itemId)) {
        errors.add('登録外の item_id: ${it.itemId}');
      }
      if (it.role.trim().isEmpty) errors.add('role が無い item があります');
      if (it.reason.trim().isEmpty) errors.add('reason が無い item があります');
    }
    for (final text in [
      result.outfitTitle,
      result.weatherSummary,
      result.weatherPoint,
      result.styleComment,
      result.caution,
      ...result.items.map((e) => e.reason),
    ]) {
      if (hasForbiddenText(text)) {
        errors.add('禁止表現またはリンクが含まれます');
        break;
      }
    }
    return AiValidationResult(errors.isEmpty, errors);
  }

  /// 登録済みアイテムのみへ絞り込んだ items を返す（表示前の安全フィルタ・§7.5）。
  static AiOutfitResult filterOwnedItems(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final ownedIds = ownedItems.map((e) => e.id).toSet();
    final filtered =
        result.items.where((i) => ownedIds.contains(i.itemId)).toList();
    return AiOutfitResult(
      outfitTitle: result.outfitTitle,
      weatherSummary: result.weatherSummary,
      items: filtered,
      weatherPoint: result.weatherPoint,
      styleComment: result.styleComment,
      caution: result.caution,
      score: result.score,
    );
  }
}
