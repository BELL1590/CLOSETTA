import '../../data/models/ai_suggestion.dart';
import '../../data/models/wardrobe_item.dart';
import '../../data/repositories/ai_repository.dart';

/// AIコーデ提案のオーケストレーション。
///
/// Edge Function 側でも検証するが、**表示前に登録済みアイテムのみへ再フィルタ**して
/// 二重に安全側へ倒す（登録外 item_id は表示しない）。
class AiOutfitService {
  final AiRepository _repo;
  AiOutfitService(this._repo);

  Future<AiOutfitResult> generate({
    required String scene,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) {
    return _repo.generateOutfit(
      scene: scene,
      mood: mood,
      useItemIds: useItemIds,
      avoidItemIds: avoidItemIds,
      weatherEnabled: weatherEnabled,
    );
  }

  /// 結果の items のうち、手持ちに存在するものだけを (AI情報, 実アイテム) で返す
  List<({AiOutfitItem ai, WardrobeItem item})> resolveOwnedItems(
    AiOutfitResult result,
    List<WardrobeItem> ownedItems,
  ) {
    final map = {for (final i in ownedItems) i.id: i};
    final resolved = <({AiOutfitItem ai, WardrobeItem item})>[];
    for (final ai in result.items) {
      final item = map[ai.itemId];
      if (item != null) resolved.add((ai: ai, item: item));
    }
    return resolved;
  }
}
