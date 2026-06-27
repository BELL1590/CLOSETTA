import '../../data/models/ai_suggestion.dart';
import '../../data/models/wardrobe_item.dart';

/// AI出力の検証結果
class AiValidationResult {
  final bool isValid;
  final List<String> errors;
  const AiValidationResult(this.isValid, this.errors);
}

/// AIコーデ出力をFlutter側でも検証する（サーバー検証の二重化）。
///
/// 検証項目（§19）：
/// - outfit_title が存在する
/// - items が配列
/// - items[].item_id が登録済みアイテムに存在する
/// - items[].role が存在する
/// - score が 0〜100
/// - 禁止ワード / ECリンク / URL を含まない
class AiOutputValidator {
  static const List<String> _bannedWords = [
    '似合わない', '似合いません', '太って見える', '老けて見える',
    '買うべき', '買いましょう', '購入すべき',
  ];
  static const List<String> _ecWords = [
    'amazon', '楽天', 'rakuten', 'zozo', 'yahoo', 'メルカリ', 'フリマ',
  ];
  static final RegExp _urlRe = RegExp(r'https?://|www\.', caseSensitive: false);

  /// 文字列に禁止表現・URL・ECワードが含まれるか
  static bool hasForbiddenText(String text) {
    final lower = text.toLowerCase();
    if (_urlRe.hasMatch(text)) return true;
    if (_ecWords.any((w) => lower.contains(w.toLowerCase()))) return true;
    if (_bannedWords.any(text.contains)) return true;
    return false;
  }

  /// AIコーデ結果を検証する。
  static AiValidationResult validateOutfit(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final errors = <String>[];
    final ownedIds = ownedItems.map((e) => e.id).toSet();

    if (result.outfitTitle.trim().isEmpty) {
      errors.add('outfit_title がありません');
    }
    if (result.items.isEmpty) {
      errors.add('items が空です');
    }
    if (result.score < 0 || result.score > 100) {
      errors.add('score が範囲外です（0〜100）');
    }
    for (final it in result.items) {
      if (!ownedIds.contains(it.itemId)) {
        errors.add('登録外の item_id が含まれます: ${it.itemId}');
      }
      if (it.role.trim().isEmpty) {
        errors.add('role がない item があります');
      }
    }
    for (final text in [
      result.outfitTitle,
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

  /// 登録済みアイテムのみへ絞り込んだ items を返す（表示前の安全フィルタ）。
  static AiOutfitResult filterOwnedItems(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final ownedIds = ownedItems.map((e) => e.id).toSet();
    final filtered = result.items.where((i) => ownedIds.contains(i.itemId)).toList();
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
