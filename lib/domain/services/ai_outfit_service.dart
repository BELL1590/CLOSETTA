import 'package:uuid/uuid.dart';

import '../../data/models/ai_suggestion.dart';
import '../../data/models/wardrobe_item.dart';
import '../../data/repositories/ai_repository.dart';

/// AIコーデ提案のオーケストレーション。
///
/// Edge Function 側でも検証するが、**表示前に登録済みアイテムのみへ再フィルタ**して
/// 二重に安全側へ倒す（登録外 item_id は表示しない）。
/// Phase 5.31：AI実行ごとに requestId を生成し、サーバー側の消費/返却の冪等キーにする。
class AiOutfitService {
  final AiRepository _repo;
  AiOutfitService(this._repo);

  static const _uuid = Uuid();

  /// AI実行1回に対応する request_id を生成する。
  String newRequestId() => _uuid.v4();

  /// AIコーデ生成。requestId 未指定なら内部で新規発行する（1タップ=1消費）。
  Future<AiOutfitResult> generate({
    required String scene,
    String? requestId,
    String? note,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) {
    return _repo.generateOutfit(
      requestId: requestId ?? newRequestId(),
      scene: scene,
      note: note,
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
