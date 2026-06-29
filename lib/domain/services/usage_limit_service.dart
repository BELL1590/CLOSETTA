import '../../core/utils/byte_format.dart';
import '../../data/models/usage_limits.dart';
import '../../data/models/usage_summary.dart';

/// Free/Premium のアイテム数・Storage容量の上限判定（Phase 5.17）。
/// 課金は未実装。Premium 判定は is_premium / plan == 'premium'。
class UsageLimitService {
  UsageLimits limitsFor({required bool isPremium, required String? plan}) {
    final premium = isPremium || plan == 'premium';
    return premium ? UsageLimits.premium : UsageLimits.free;
  }

  /// 新規アイテムを追加できるか（item count 上限）。
  /// Premium は maxItems が大きいだけで判定式は共通。
  bool canAddItem(UsageSummary summary) =>
      summary.itemCount < summary.maxItems;

  /// 画像を追加できるか（storage 上限）。
  /// estimatedAdditionalBytes は圧縮後 original + thumb の合計。
  /// 編集での差し替えは、呼び出し側で旧画像分を差し引いた値を渡す。
  bool canAddImage({
    required UsageSummary summary,
    required int estimatedAdditionalBytes,
  }) {
    return summary.storageBytes + estimatedAdditionalBytes <=
        summary.maxStorageBytes;
  }

  /// 新規登録をブロックする理由（無ければ null）。
  String? blockedReasonForNewItem(UsageSummary summary) {
    if (canAddItem(summary)) return null;
    return '無料プランの登録上限に達しています。不要なアイテムを削除してください。';
  }

  /// 画像アップロードをブロックする理由（無ければ null）。
  String? blockedReasonForImageUpload({
    required UsageSummary summary,
    required int estimatedAdditionalBytes,
  }) {
    if (canAddImage(
      summary: summary,
      estimatedAdditionalBytes: estimatedAdditionalBytes,
    )) {
      return null;
    }
    return '無料プランの画像容量上限に達するため、この画像は登録できません。'
        '不要な画像を削除してください。';
  }

  /// 使用状況カードの状態メッセージ。
  String statusMessage(UsageSummary summary) {
    final rate = summary.worstUsageRate;
    if (rate >= 1.0) {
      return summary.isPremium
          ? 'プランの上限に達しています。'
          : '無料プランの上限に達しています。新しい登録はできません';
    }
    if (rate >= 0.95) {
      return 'まもなく上限に達します。不要なアイテムや画像を削除してください';
    }
    if (rate >= 0.8) {
      return summary.isPremium
          ? '上限に近づいています'
          : '無料プランの上限に近づいています';
    }
    return 'まだ余裕があります';
  }

  /// 容量の表示用（例: 42.3 MB / 300 MB）。
  String storageLabel(UsageSummary summary) =>
      '${ByteFormat.human(summary.storageBytes)} / '
      '${ByteFormat.human(summary.maxStorageBytes)}';

  String itemLabel(UsageSummary summary) =>
      '${summary.itemCount} / ${summary.maxItems} 件';
}
