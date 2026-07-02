import '../../data/models/usage_limits.dart';
import '../../data/models/usage_summary.dart';

/// Free/Premium の上限判定（Phase 5.17 / 5.28 で一本化）。
/// 画像容量による制限は廃止し、件数のみで判定する。
/// **Premium 判定は plan == 'premium' を正とする（is_premium は使わない）。**
/// クローゼット・購入予定メモの上限ゲートはすべて本サービスを通すこと。
class UsageLimitService {
  UsageLimits limitsFor({required String? plan}) {
    return plan == 'premium' ? UsageLimits.premium : UsageLimits.free;
  }

  /// 新規アイテムを追加できるか（item count 上限）。
  /// Premium は maxItems が大きいだけで判定式は共通。
  bool canAddItem(UsageSummary summary) =>
      summary.itemCount < summary.maxItems;

  /// 新規登録をブロックする理由（無ければ null）。
  String? blockedReasonForNewItem(UsageSummary summary) {
    if (canAddItem(summary)) return null;
    return summary.isPremium
        ? 'プランの登録上限（${summary.maxItems}点）に達しています。不要なアイテムを削除してください。'
        : '無料プランの登録上限（${summary.maxItems}点）に達しています。不要なアイテムを削除してください。';
  }

  /// 使用状況カードの状態メッセージ（登録件数ベース）。
  String statusMessage(UsageSummary summary) {
    final rate = summary.itemUsageRate;
    if (rate >= 1.0) {
      return summary.isPremium
          ? 'プランの登録上限に達しています'
          : '無料プランの登録上限に達しています。新しい登録はできません';
    }
    if (rate >= 0.95) {
      return 'まもなく登録上限に達します。不要なアイテムを削除してください';
    }
    if (rate >= 0.8) {
      return summary.isPremium
          ? '登録上限に近づいています'
          : '無料プランの登録上限に近づいています';
    }
    return 'まだ登録できます';
  }

  String itemLabel(UsageSummary summary) =>
      '${summary.itemCount} / ${summary.maxItems} 件';

  // ---- 購入予定メモ（Phase 5.21・件数のみで判定） ----

  /// 新規の購入予定メモを追加できるか（件数上限）。
  bool canAddPurchaseMemo(UsageSummary summary) =>
      summary.maxPurchaseMemos <= 0 ||
      summary.purchaseMemoCount < summary.maxPurchaseMemos;

  /// 新規追加をブロックする理由（無ければ null）。編集・画像変更は止めない。
  String? blockedReasonForNewMemo(UsageSummary summary) {
    if (canAddPurchaseMemo(summary)) return null;
    return summary.isPremium
        ? 'プレミアムプランでは購入予定メモを${summary.maxPurchaseMemos}件まで保存できます。不要なメモを削除してください。'
        : '無料プランでは購入予定メモを${summary.maxPurchaseMemos}件まで保存できます。不要なメモを削除してください。';
  }

  String purchaseMemoLabel(UsageSummary summary) =>
      '${summary.purchaseMemoCount} / ${summary.maxPurchaseMemos} 件';
}
