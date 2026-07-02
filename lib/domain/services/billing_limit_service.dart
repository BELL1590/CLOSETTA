import '../../core/constants/plan_constants.dart';
import '../../data/models/user_profile.dart';

/// AI 系の回数制限のクライアント側ゲーティング（表示用の先回り判定）。
///
/// 厳密な日次/月次カウントは Edge Functions 側で判定する。
/// **件数系（クローゼット・購入予定メモ）の上限は UsageLimitService + UsageLimits に
/// 一本化済み（Phase 5.28）。ここに件数判定を追加しないこと。**
class BillingLimitService {
  /// AIコーデの1日の上限（表示用）。Premium 判定は plan を正とする。
  int aiOutfitDailyLimit(UserProfile? user) =>
      (user?.isPremium ?? false)
          ? PlanLimits.premiumAiOutfitPerDay
          : PlanLimits.freeAiOutfitPerDay;
}
