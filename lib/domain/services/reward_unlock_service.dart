import '../../data/repositories/analytics_repository.dart';
import 'analytics_service.dart';
import 'credit_service.dart';

/// リワード広告視聴 → 一時解放（§19）。
///
/// v1は視聴成功をモック。成功時に reward_credits を付与し、
/// reward_ad / ad_events / feature_usage_logs を記録する。
class RewardUnlockService {
  final AnalyticsService _analytics;
  final AnalyticsRepository _analyticsRepo;
  final CreditService _credit;

  RewardUnlockService(this._analytics, this._analyticsRepo, this._credit);

  /// 広告視聴開始を記録
  void onAdStarted(String placement) {
    _analytics
        .log(AppEvents.rewardAdStarted, properties: {'placement': placement});
    _analyticsRepo.logAdEvent(placement: placement, eventType: 'started');
  }

  /// 視聴成功時の解放処理。reward_credits を+1（Edge Function 経由・Phase 5.28）。
  /// feature_usage_logs はサーバー側（RPC）が記録する（クライアントは書けない）。
  Future<void> onAdCompleted(String placement) async {
    _analyticsRepo.logAdEvent(placement: placement, eventType: 'completed');
    _analytics
        .log(AppEvents.rewardAdCompleted, properties: {'placement': placement});
    await _credit.grantReward();
  }

  /// 視聴失敗（任意）
  void onAdFailed(String placement) {
    _analyticsRepo.logAdEvent(placement: placement, eventType: 'failed');
  }
}
