import '../../core/constants/plan_constants.dart';
import '../../data/models/user_profile.dart';

/// Free/Premium 制限のクライアント側ゲーティング
///
/// 厳密な日次/月次カウントは Edge Functions 側で判定するが、
/// UI で先回りして Paywall を出すための簡易判定をここに集約する。
class BillingLimitService {
  /// クローゼット登録上限に達しているか
  bool isWardrobeLimitReached(UserProfile? user, int currentCount) {
    if (user?.isPremium ?? false) return false;
    return currentCount >= PlanLimits.freeWardrobeItems;
  }

  // 購入予定メモの上限は月次から総数へ変更済み（Phase 5.21）。
  // 判定は UsageLimitService.blockedReasonForNewMemo（Free 20 / Premium 200）を使う。

  String get wardrobeLimitMessage =>
      '無料プランの登録上限（${PlanLimits.freeWardrobeItems}点）に達しました。';

  /// AIコーデの1日の上限（表示用）
  int aiOutfitDailyLimit(UserProfile? user) =>
      (user?.isPremium ?? false)
          ? PlanLimits.premiumAiOutfitPerDay
          : PlanLimits.freeAiOutfitPerDay;
}
