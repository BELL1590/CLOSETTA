import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/datasources/supabase/supabase_client_provider.dart';
import '../data/models/credit_balance.dart';
import '../data/models/outfit.dart';
import '../data/models/purchase_memo.dart';
import '../data/models/usage_summary.dart';
import '../data/models/user_profile.dart';
import '../data/models/wardrobe_item.dart';
import '../data/models/weather_context.dart';
import '../data/repositories/ai_credit_repository.dart';
import '../data/repositories/ai_image_tagging_repository.dart';
import '../data/repositories/ai_repository.dart';
import '../data/repositories/analytics_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/billing_repository.dart';
import '../data/repositories/outfit_repository.dart';
import '../data/repositories/purchase_memo_repository.dart';
import '../data/repositories/share_card_repository.dart';
import '../data/repositories/subscription_sync_repository.dart';
import '../data/repositories/usage_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/wardrobe_repository.dart';
import '../data/repositories/weather_repository.dart';
import '../domain/services/ai_credit_service.dart';
import '../domain/services/ai_outfit_service.dart';
import '../domain/services/analytics_service.dart';
import '../domain/services/auth_controller.dart';
import '../domain/services/billing_limit_service.dart';
import '../domain/services/closet_diagnosis_service.dart';
import '../domain/services/cost_analysis_service.dart';
import '../domain/services/credit_service.dart';
import '../data/repositories/ad_reward_repository.dart';
import '../domain/services/ads/ads_service.dart';
import '../domain/services/ads/admob_ads_service.dart';
import '../data/models/notification_settings.dart';
import '../data/repositories/consent_repository.dart';
import '../data/repositories/notification_settings_repository.dart';
import '../data/repositories/push_token_repository.dart';
import '../domain/services/push/fcm_push_service.dart';
import '../domain/services/push/installation_id_store.dart';
import '../domain/services/push/push_controller.dart';
import '../domain/services/push/push_service.dart';
import '../domain/services/reward_unlock_service.dart';
import '../domain/services/revenuecat/revenuecat_service.dart';
import '../domain/services/revenuecat/rc_revenuecat_service.dart';
import '../config/env.dart';
import '../config/feature_flags.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../domain/services/share_card_render_service.dart';
import '../domain/services/usage_limit_service.dart';
import '../domain/services/weather_service.dart';
import 'theme/app_design_theme.dart';
import 'theme/app_theme_color.dart';
import 'theme/color_tokens.dart';
import 'theme/design_tokens.dart';
import 'theme/design_theme_cache.dart';
import 'theme/theme_color_cache.dart';
import '../shared/services/image_pick_service.dart';
import '../shared/services/recent_image_preview_cache.dart';
import '../shared/services/signed_url_cache_service.dart';

// ---------------- リポジトリ ----------------
final authRepositoryProvider = Provider((_) => AuthRepository());
final userRepositoryProvider = Provider((_) => UserRepository());
final consentRepositoryProvider = Provider((_) => ConsentRepository());
final wardrobeRepositoryProvider = Provider((_) => WardrobeRepository());
final outfitRepositoryProvider = Provider((_) => OutfitRepository());
final weatherRepositoryProvider = Provider((_) => WeatherRepository());
final aiRepositoryProvider = Provider((_) => AiRepository());
final purchaseMemoRepositoryProvider = Provider((_) => PurchaseMemoRepository());
final shareCardRepositoryProvider = Provider((_) => ShareCardRepository());
final billingRepositoryProvider = Provider((_) => BillingRepository());
final analyticsRepositoryProvider = Provider((_) => AnalyticsRepository());
final aiCreditRepositoryProvider = Provider((_) => AiCreditRepository());
final aiImageTaggingRepositoryProvider =
    Provider((_) => AiImageTaggingRepository());

// ---------------- サービス ----------------
final analyticsServiceProvider =
    Provider((ref) => AnalyticsService(ref.read(analyticsRepositoryProvider)));
final weatherServiceProvider =
    Provider((ref) => WeatherService(ref.read(weatherRepositoryProvider)));
final aiOutfitServiceProvider =
    Provider((ref) => AiOutfitService(ref.read(aiRepositoryProvider)));
final creditServiceProvider =
    Provider((ref) => CreditService(ref.read(billingRepositoryProvider)));
final aiCreditServiceProvider =
    Provider((ref) => AiCreditService(ref.read(aiCreditRepositoryProvider)));
final billingLimitServiceProvider = Provider((_) => BillingLimitService());
final imagePickServiceProvider = Provider((_) => ImagePickService());

/// signed URL を storagePath 単位でキャッシュ（TTL 23時間）。
final signedUrlCacheServiceProvider = Provider<SignedUrlCacheService>((ref) {
  return SignedUrlCacheService(
    (path) => ref.read(wardrobeRepositoryProvider).signedImageUrl(path),
  );
});

/// 登録/更新直後の一時ローカルプレビュー（セッション内のみ）。
final recentImagePreviewCacheProvider =
    Provider((_) => RecentImagePreviewCache());
final authControllerProvider =
    NotifierProvider<AuthController, AppAuthState>(AuthController.new);
final costAnalysisServiceProvider = Provider((_) => CostAnalysisService());
final closetDiagnosisServiceProvider = Provider((_) => ClosetDiagnosisService());
final shareCardRenderServiceProvider = Provider((_) => ShareCardRenderService());
final rewardUnlockServiceProvider = Provider((ref) => RewardUnlockService(
      ref.read(analyticsServiceProvider),
      ref.read(analyticsRepositoryProvider),
      ref.read(creditServiceProvider),
    ));

// ---------------- 状態・データ ----------------
/// 認証ユーザーIDの単一の取得元（PROD-5 §4）。
/// 各 Provider が Supabase を直接バラバラに読むと Riverpod の依存追跡に乗らず
/// ユーザー切替時に再評価されないため、ここへ集約する。
final currentUserIdProvider = Provider<String?>((ref) {
  final s = ref.watch(authControllerProvider);
  return s is Authenticated ? s.userId : null;
});

/// user 固有の取得結果を、取得中のユーザー切替（古い非同期の後着）から守る。
/// - 取得開始時と現在の session user が異なれば結果を破棄（§9）。
/// - 別ユーザー行の混入を検知したら表示しない（§17・防御）。
List<T> _guardUserScopedRows<T>(
  Ref ref,
  List<T> rows,
  String? startedUserId,
  String? Function(T row) ownerOf,
) {
  if (SupabaseClientProvider.currentUserId != startedUserId) {
    return const [];
  }
  if (startedUserId != null) {
    final leaked = rows.any((r) {
      final owner = ownerOf(r);
      return owner != null && owner.isNotEmpty && owner != startedUserId;
    });
    if (leaked) {
      ref.read(analyticsServiceProvider).log(AppEvents.crossUserDataBlocked);
      return const [];
    }
  }
  return rows;
}

final currentProfileProvider = FutureProvider<UserProfile?>((ref) async {
  return ref.read(userRepositoryProvider).fetchCurrentProfile();
});

final creditBalanceProvider = FutureProvider<CreditBalance>((ref) async {
  return ref.read(creditServiceProvider).balance();
});

// ---------------- 課金（RevenueCat・Phase PROD-2）----------------
/// RevenueCat 連携サービス。mock / 未対応プラットフォーム / キー未設定では
/// Noop（購入不可・UI は「価格情報を取得できませんでした」）に退避する。
/// 実サービスは iOS/Android かつ公開キー設定時のみ使う（native 呼び出しは
/// テスト・mock では発生しない）。
final revenueCatServiceProvider = Provider<RevenueCatService>((ref) {
  if (Env.useMock) return const NoopRevenueCatService();
  return RcRevenueCatService();
});

/// 購入直後の Supabase 明示同期。
final subscriptionSyncRepositoryProvider =
    Provider((_) => SubscriptionSyncRepository());

/// Paywall の月額・年額プラン（ストア取得のローカライズ価格）。
/// 取得不可（キー未設定・オフライン等）なら空 → 価格取得不可表示。
final offeringsProvider = FutureProvider<List<RcPlan>>((ref) async {
  final svc = ref.watch(revenueCatServiceProvider);
  if (!svc.isAvailable) return const [];
  return svc.getPlans();
});

// ---------------- 広告（AdMob・Phase PROD-3）----------------
/// AdMob 連携サービス。mock（テスト含む）では Noop（広告なしで安全動作）。
final adsServiceProvider = Provider<AdsService>((ref) {
  if (Env.useMock) return const NoopAdsService();
  return AdmobAdsService(ref.read(analyticsServiceProvider));
});

/// リワード SSV セッション作成。
final adRewardRepositoryProvider = Provider((_) => AdRewardRepository());

/// 広告を出してよいか（中央ゲート・Phase PROD-3 §13）。
/// - Feature Flag ON
/// - プロフィール取得済み（plan loading / unknown = 広告なし）
/// - Free のみ
/// 同意（canRequestAds）・ID 検証は AdsService 側が担う。
final adsAllowedProvider = Provider<bool>((ref) {
  if (!FeatureFlags.ads) return false;
  final profile = ref.watch(currentProfileProvider);
  return profile.maybeWhen(
    data: (u) => u != null && !u.isPremium,
    orElse: () => false, // loading / error / 未取得 → 広告なし
  );
});

/// UMP Privacy Options が必要か（設定画面の導線表示）。
final adPrivacyOptionsRequiredProvider = FutureProvider<bool>((ref) async {
  return ref.watch(adsServiceProvider).isPrivacyOptionsRequired();
});

// ---------------- Push通知（FCM・Phase PROD-4）----------------
/// Push サービス。mock（テスト含む）/ Firebase 未設定では Noop
/// （通知なしで安全動作・クラッシュしない）。
final pushServiceProvider = Provider<PushService>((ref) {
  // mock（テスト含む）は Noop。実機は FcmPushService（生成 firebase_options を使用）。
  // Firebase 未設定・未対応プラットフォームでは FcmPushService.isAvailable=false
  // となり、内部で安全に Noop 相当の動作にフォールバックする。
  if (Env.useMock) return const NoopPushService();
  return FcmPushService(ref.read(analyticsServiceProvider));
});

final pushTokenRepositoryProvider = Provider((_) => PushTokenRepository());
final notificationSettingsRepositoryProvider =
    Provider((_) => NotificationSettingsRepository());
final installationIdStoreProvider = Provider((_) => const InstallationIdStore());

/// 通知タップで開くべき route（allowlist 検証済み・認証後に app.dart が消費）。
final pendingPushRouteProvider = StateProvider<String?>((_) => null);

/// Push のライフサイクル管理（login 同期・設定ON/OFF・logout 解除）。
final pushControllerProvider = Provider<PushController>((ref) {
  return PushController(
    push: ref.read(pushServiceProvider),
    tokenRepository: ref.read(pushTokenRepositoryProvider),
    settingsRepository: ref.read(notificationSettingsRepositoryProvider),
    installationIdStore: ref.read(installationIdStoreProvider),
    analytics: ref.read(analyticsServiceProvider),
    onDeepLinkRoute: (route) =>
        ref.read(pendingPushRouteProvider.notifier).state = route,
  );
});

/// 通知設定（既定はすべて OFF）。
final notificationSettingsProvider =
    FutureProvider<NotificationSettings>((ref) async {
  return ref.read(notificationSettingsRepositoryProvider).fetch();
});

/// 端末の通知権限状態（設定画面の表示用）。
final pushPermissionStatusProvider =
    FutureProvider<PushPermissionStatus>((ref) async {
  return ref.watch(pushServiceProvider).permissionStatus();
});

final todayWeatherProvider = FutureProvider<WeatherContext?>((ref) async {
  // 天気はユーザーの登録地域（profile）から導出する。profile を watch するため
  // ユーザー切替で自動再計算されるが、取得中の切替（後着）に対しても守る。
  final startedUserId = SupabaseClientProvider.currentUserId;
  final user = await ref.watch(currentProfileProvider.future);
  final weather = await ref.read(weatherServiceProvider).todayWeather(user);
  // 取得中にユーザーが変わっていたら、前ユーザーの地域天気を出さない（§9/§14）。
  if (SupabaseClientProvider.currentUserId != startedUserId) return null;
  return weather;
});

/// 見た目テーマ（Phase 5.24 / UI-7A）。
/// 優先順位：1) users.design_theme（取得済み）→ 2) 前回スキンキャッシュ → 3) standard。
/// 認証前（プロフィール未取得）はキャッシュで判定する（Rose ログイン画面等）。
final designThemeProvider = Provider<AppDesignTheme>((ref) {
  final profile = ref.watch(currentProfileProvider).valueOrNull;
  if (profile != null) return AppDesignTheme.fromValue(profile.designTheme);
  return ref.watch(cachedDesignThemeProvider);
});

/// デザインスキンの補助キャッシュ（Phase UI-7A・SharedPreferences）。
final designThemeCacheProvider =
    Provider<DesignThemeCache>((_) => const DesignThemeCache());

/// 起動直後（プロフィール取得前）に使う前回デザインスキン。main で seed する。
final cachedDesignThemeProvider =
    StateProvider<AppDesignTheme>((_) => AppDesignTheme.standard);

final designTokensProvider = Provider<DesignTokens>((ref) {
  return DesignTokens.forTheme(ref.watch(designThemeProvider));
});

/// テーマカラーの補助キャッシュ（Phase 5.25.1・SharedPreferences）。
final themeColorCacheProvider =
    Provider<ThemeColorCache>((_) => const ThemeColorCache());

/// 起動直後（プロフィール取得前）に使う前回テーマカラー。main で seed する。
final cachedThemeColorProvider =
    StateProvider<AppThemeColor>((_) => AppThemeColor.closettaPink);

/// テーマカラー（Phase 5.24.1 / 5.25.1）。
/// 優先順位：1) users.theme_color（取得済み）→ 2) 前回色キャッシュ → 3) closettaPink。
final themeColorProvider = Provider<AppThemeColor>((ref) {
  final profile = ref.watch(currentProfileProvider).valueOrNull;
  if (profile != null) return AppThemeColor.fromValue(profile.themeColor);
  // プロフィール未取得時は前回色（キャッシュ）で起動画面を表示する。
  return ref.watch(cachedThemeColorProvider);
});

/// テーマカラー × デザインスキン（Phase 5.29）の最終カラートークン。
final colorTokensProvider = Provider<ColorTokens>((ref) {
  return ColorTokens.forTheme(
    ref.watch(themeColorProvider),
    ref.watch(designThemeProvider),
  );
});

/// クローゼットのカテゴリフィルタ
final selectedCategoryProvider = StateProvider<String?>((_) => null);

/// クローゼット一覧（カテゴリでフィルタ）
final closetItemsProvider = FutureProvider<List<WardrobeItem>>((ref) async {
  final category = ref.watch(selectedCategoryProvider);
  final startedUserId = SupabaseClientProvider.currentUserId;
  final items =
      await ref.read(wardrobeRepositoryProvider).fetchItems(mainCategory: category);
  return _guardUserScopedRows(ref, items, startedUserId, (i) => i.userId);
});

/// フィルタに依存しない全アイテム（Home統計・着用記録・AI結果・診断で使用）
final allItemsProvider = FutureProvider<List<WardrobeItem>>((ref) async {
  final startedUserId = SupabaseClientProvider.currentUserId;
  final items = await ref.read(wardrobeRepositoryProvider).fetchItems();
  return _guardUserScopedRows(ref, items, startedUserId, (i) => i.userId);
});

/// コーデ一覧（aiGenerated で絞り込み）
final outfitsProvider =
    FutureProvider.family<List<Outfit>, bool?>((ref, ai) async {
  final startedUserId = SupabaseClientProvider.currentUserId;
  final outfits =
      await ref.read(outfitRepositoryProvider).fetchOutfits(aiGenerated: ai);
  return _guardUserScopedRows(ref, outfits, startedUserId, (o) => o.userId);
});

/// 購入予定メモ一覧
final purchaseMemosProvider = FutureProvider<List<PurchaseMemo>>((ref) async {
  final startedUserId = SupabaseClientProvider.currentUserId;
  final memos = await ref.read(purchaseMemoRepositoryProvider).fetchMemos();
  return _guardUserScopedRows(ref, memos, startedUserId, (m) => m.userId);
});

/// アイテム画像の signed URL（private bucket・storagePath単位でキャッシュ）。
/// build 内では本 provider を watch し、createSignedUrl を直接呼ばない。
/// 失敗時は null を返し、呼び出し側は placeholder を表示する（クラッシュさせない）。
final wardrobeSignedUrlProvider =
    FutureProvider.family<String?, String>((ref, storagePath) async {
  return ref.read(signedUrlCacheServiceProvider).getUrl(storagePath);
});

/// 購入予定メモ画像の signed URL（private bucket・storagePath単位でキャッシュ）。
final memoSignedUrlCacheServiceProvider = Provider<SignedUrlCacheService>((ref) {
  return SignedUrlCacheService(
    (path) => ref.read(purchaseMemoRepositoryProvider).signedImageUrl(path),
  );
});

final memoSignedUrlProvider =
    FutureProvider.family<String?, String>((ref, storagePath) async {
  return ref.read(memoSignedUrlCacheServiceProvider).getUrl(storagePath);
});

/// ユーザー固有の状態を**すべて**破棄する（アカウント切替・ログアウト時・PROD-5）。
///
/// keepAlive の FutureProvider は auth 変化では自動更新されないため、
/// 別ユーザーのプロフィール・クローゼット・課金・画像キャッシュが残らないよう
/// ここで一括 invalidate ＋ メモリキャッシュ clear する。
/// AuthController（onAuthStateChange の単一購読）から呼ぶ。
void resetUserScopedState(Ref ref) {
  // ユーザー固有の FutureProvider（family は全インスタンスが対象）。
  ref.invalidate(currentProfileProvider);
  ref.invalidate(creditBalanceProvider);
  ref.invalidate(usageSummaryProvider);
  ref.invalidate(closetItemsProvider);
  ref.invalidate(allItemsProvider);
  ref.invalidate(purchaseMemosProvider);
  ref.invalidate(outfitsProvider);
  ref.invalidate(todayWeatherProvider);
  ref.invalidate(notificationSettingsProvider);
  ref.invalidate(pushPermissionStatusProvider);
  ref.invalidate(wardrobeSignedUrlProvider);
  ref.invalidate(memoSignedUrlProvider);
  // 選択・フィルタ等の一時 UI 状態。
  ref.invalidate(selectedCategoryProvider);
  // メモリキャッシュ（署名付きURL・一時プレビュー）を破棄。
  ref.read(signedUrlCacheServiceProvider).clear();
  ref.read(memoSignedUrlCacheServiceProvider).clear();
  ref.read(recentImagePreviewCacheProvider).clear();
}

/// AIクレジット消費/返却後の再読込（Phase 5.30）。残高・使用状況を更新する。
/// dispose 安全にするため ProviderContainer を受け取る（Phase 5.27 方針）。
void invalidateAiCreditState(ProviderContainer container) {
  container.invalidate(creditBalanceProvider);
  container.invalidate(usageSummaryProvider);
}

/// 購入予定メモ系の再読込（追加/削除後に使用状況も更新する）。
/// dispose 安全にするため ProviderContainer を受け取る（Phase 5.27）。
/// 画面側は await 前に `ProviderScope.containerOf(context, listen: false)` で退避する。
void invalidatePurchaseMemos(ProviderContainer container) {
  container.invalidate(purchaseMemosProvider);
  container.invalidate(usageSummaryProvider);
}

/// メモ画像のキャッシュ（signed URL）を破棄する（dispose 安全・container 経由）。
void evictMemoImageCache(
  ProviderContainer container, {
  String? imageStoragePath,
  String? thumbnailStoragePath,
}) {
  final cache = container.read(memoSignedUrlCacheServiceProvider);
  for (final path in [imageStoragePath, thumbnailStoragePath]) {
    if (path == null || path.isEmpty) continue;
    cache.invalidate(path);
    container.invalidate(memoSignedUrlProvider(path));
    CachedNetworkImage.evictFromCache('', cacheKey: path);
  }
}

/// 使用状況（Phase 5.17）
final usageRepositoryProvider = Provider((_) => UsageRepository());
final usageLimitServiceProvider = Provider((_) => UsageLimitService());
final usageSummaryProvider = FutureProvider<UsageSummary>((ref) async {
  return ref.read(usageRepositoryProvider).fetchUsageSummary();
});

/// 全データ再読込のヘルパ。登録/削除後に使用状況も更新する。
/// dispose 安全にするため ProviderContainer を受け取る（Phase 5.27）。
void invalidateWardrobe(ProviderContainer container) {
  container.invalidate(closetItemsProvider);
  container.invalidate(allItemsProvider);
  container.invalidate(usageSummaryProvider);
}

/// 画像のキャッシュ（signed URL / 画像バイト / 一時プレビュー）を破棄する。
/// アイテム削除・画像削除・画像変更/再upload 後に呼ぶ（dispose 安全・container 経由）。
void evictWardrobeImageCache(
  ProviderContainer container, {
  String? imageStoragePath,
  String? thumbnailStoragePath,
  String? itemId,
}) {
  final cache = container.read(signedUrlCacheServiceProvider);
  for (final path in [imageStoragePath, thumbnailStoragePath]) {
    if (path == null || path.isEmpty) continue;
    cache.invalidate(path);
    container.invalidate(wardrobeSignedUrlProvider(path));
    // CachedNetworkImage は cacheKey=storagePath。古い画像バイトを破棄する。
    CachedNetworkImage.evictFromCache('', cacheKey: path);
  }
  if (itemId != null && itemId.isNotEmpty) {
    container.read(recentImagePreviewCacheProvider).remove(itemId);
  }
}
