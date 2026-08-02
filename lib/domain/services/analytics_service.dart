import '../../data/repositories/analytics_repository.dart';

/// 計測イベント名（仕様書 13）
class AppEvents {
  static const String appOpen = 'app_open';
  static const String signupStarted = 'signup_started';
  static const String signupCompleted = 'signup_completed';
  // メールOTP認証（Phase PROD-5）。メール全文・OTP・user_id・JWT は載せない。
  static const String emailOtpStarted = 'email_otp_started';
  static const String emailOtpSent = 'email_otp_sent';
  static const String emailOtpSendFailed = 'email_otp_send_failed';
  static const String emailOtpVerifyStarted = 'email_otp_verify_started';
  static const String emailOtpVerified = 'email_otp_verified';
  static const String emailOtpVerifyFailed = 'email_otp_verify_failed';
  static const String emailOtpResent = 'email_otp_resent';
  // アカウント切替・セッション整合（Phase PROD-5 P0）。user.id はハッシュ先頭12桁のみ。
  static const String authStateSignedOut = 'auth_state_signed_out';
  static const String authUserChanged = 'auth_user_changed';
  static const String unexpectedSessionRestored = 'unexpected_session_restored';
  static const String crossUserDataBlocked = 'cross_user_data_blocked';
  static const String onboardingStarted = 'onboarding_started';
  static const String onboardingCompleted = 'onboarding_completed';
  static const String locationSet = 'location_set';
  static const String itemAddStarted = 'item_add_started';
  static const String itemAdded = 'item_added';
  static const String itemAdded1 = 'item_added_1';
  static const String itemAdded3 = 'item_added_3';
  static const String itemAdded10 = 'item_added_10';
  static const String accessoryAdded = 'accessory_added';
  static const String weatherCardViewed = 'weather_card_viewed';
  static const String aiOutfitButtonTapped = 'ai_outfit_button_tapped';
  static const String aiOutfitGenerated = 'ai_outfit_generated';
  static const String aiOutfitSaved = 'ai_outfit_saved';
  static const String aiOutfitShared = 'ai_outfit_shared';
  static const String aiOutfitLimitReached = 'ai_outfit_limit_reached';
  static const String wearLogAdded = 'wear_log_added';
  static const String purchaseMemoAdded = 'purchase_memo_added';
  static const String shoppingCheckStarted = 'shopping_check_started';
  static const String shoppingCheckCompleted = 'shopping_check_completed';
  static const String diagnosisStarted = 'diagnosis_started';
  static const String diagnosisCompleted = 'diagnosis_completed';
  static const String shareCardCreated = 'share_card_created';
  static const String shareCardOpened = 'share_card_opened';
  static const String shareCardGenerated = 'share_card_generated';
  static const String shareCardShared = 'share_card_shared';
  static const String shareCardFailed = 'share_card_failed';
  static const String paywallViewed = 'paywall_viewed';
  static const String rewardAdStarted = 'reward_ad_started';
  static const String rewardAdCompleted = 'reward_ad_completed';
  static const String subscriptionStarted = 'subscription_started';
  static const String subscriptionCancelled = 'subscription_cancelled';
  // 課金（RevenueCat・Phase PROD-2）。レシート・注文ID等は載せない。
  static const String planSelected = 'plan_selected';
  static const String purchaseStarted = 'purchase_started';
  static const String purchaseCancelled = 'purchase_cancelled';
  static const String purchaseSucceeded = 'purchase_succeeded';
  static const String purchaseFailed = 'purchase_failed';
  static const String restoreStarted = 'restore_started';
  static const String restoreSucceeded = 'restore_succeeded';
  static const String restoreNoPurchase = 'restore_no_purchase';
  static const String restoreFailed = 'restore_failed';
  static const String subscriptionManagementOpened =
      'subscription_management_opened';
  // Paywall・Premium 反映確認（Phase UI-8）。価格文字列・レシート・注文IDは載せない。
  static const String paywallPlanSelected = 'paywall_plan_selected';
  static const String premiumSyncRetry = 'premium_sync_retry';
  static const String premiumSyncConfirmed = 'premium_sync_confirmed';
  // 広告（AdMob・Phase PROD-3）。IDFA/AAID・Ad Unit ID 全文は載せない。
  static const String adConsentCompleted = 'ad_consent_completed';
  static const String attStatusUpdated = 'att_status_updated';
  static const String bannerLoaded = 'banner_loaded';
  static const String rewardedShown = 'rewarded_shown';
  static const String rewardedEarnedClient = 'rewarded_earned_client';
  static const String rewardedSsvConfirmed = 'rewarded_ssv_confirmed';
  static const String rewardedSsvFailed = 'rewarded_ssv_failed';
  // SSV 反映確認（Phase UI-8）。session ID・custom_data は載せない。
  static const String rewardConfirmationConfirmed =
      'reward_confirmation_confirmed';
  static const String rewardConfirmationPending = 'reward_confirmation_pending';
  static const String privacyOptionsOpened = 'privacy_options_opened';
  // Push通知（Phase PROD-4）。Token・user_id・payload 全文は載せない。
  static const String notificationPermissionGranted =
      'notification_permission_granted';
  static const String notificationPermissionDenied =
      'notification_permission_denied';
  static const String notificationSettingUpdated =
      'notification_setting_updated';
  static const String pushTokenRegistered = 'push_token_registered';
  static const String pushTokenRefreshed = 'push_token_refreshed';
  static const String notificationReceivedForeground =
      'notification_received_foreground';
  static const String notificationOpened = 'notification_opened';
  static const String notificationDeepLinked = 'notification_deep_linked';
  // 管理者テストPush（本番FCM経路の疎通確認）。token/本文/メールは載せない。
  static const String adminTestPushRequested = 'admin_test_push_requested';
  static const String adminTestPushSent = 'admin_test_push_sent';
  static const String adminTestPushFailed = 'admin_test_push_failed';
  // 管理者一斉配信（キュー投入まで。送信の完了はサーバー側で集計）。
  static const String adminBroadcastPreviewed = 'admin_broadcast_previewed';
  static const String adminBroadcastQueued = 'admin_broadcast_queued';
  static const String adminBroadcastFailed = 'admin_broadcast_failed';
}

/// イベント計測サービス（fire-and-forget）
class AnalyticsService {
  final AnalyticsRepository _repo;
  AnalyticsService(this._repo);

  void log(String eventName, {Map<String, dynamic> properties = const {}}) {
    // 失敗してもアプリ動作を止めない
    _repo.logEvent(eventName, properties);
  }
}
