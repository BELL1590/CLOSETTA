import 'dart:async';
import 'dart:io' show Platform;

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../config/env.dart';
import '../analytics_service.dart';
import 'ad_unit_ids.dart';
import 'ads_service.dart';

/// 本番 AdMob 連携（google_mobile_ads / UMP / ATT・Phase PROD-3）。
///
/// - 初期化は1回だけ（build 内で呼ばない）。
///   フロー: requestConsentInfoUpdate → 必要なら同意フォーム → canRequestAds
///   → MobileAds.initialize。同意拒否でもアプリ利用は妨げない。
/// - Ad Unit ID は resolveAdUnitId で検証（Release はテストID/placeholder 拒否）。
///   ID が無ければ広告をロードしない（クラッシュしない）。
/// - ログに IDFA / AAID / Ad Unit ID 全文 / user_id を出さない。
class AdmobAdsService implements AdsService {
  final AnalyticsService _analytics;
  AdmobAdsService(this._analytics);

  bool _initializing = false;
  bool _sdkInitialized = false;
  bool _canRequestAds = false;
  bool _attRequested = false;
  RewardedAd? _rewarded;
  final List<BannerAd> _banners = [];

  bool get _supportedPlatform => Platform.isAndroid || Platform.isIOS;

  // dart-define があれば優先し、無ければプラットフォーム別の本番既定 ID を使う。
  // Android/iOS の広告ユニットは相互に流用しない。
  String get _bannerUnitId {
    if (Platform.isIOS) {
      final env = Env.admobIosBannerAdUnitId;
      return env.isNotEmpty ? env : AdmobProdIds.iosBanner;
    }
    final env = Env.admobAndroidBannerAdUnitId;
    return env.isNotEmpty ? env : AdmobProdIds.androidBanner;
  }

  String get _bannerTestId =>
      Platform.isIOS ? AdmobTestIds.iosBanner : AdmobTestIds.androidBanner;

  String get _rewardedUnitId {
    if (Platform.isIOS) {
      final env = Env.admobIosRewardedAdUnitId;
      return env.isNotEmpty ? env : AdmobProdIds.iosRewarded;
    }
    final env = Env.admobAndroidRewardedAdUnitId;
    return env.isNotEmpty ? env : AdmobProdIds.androidRewarded;
  }

  String get _rewardedTestId => Platform.isIOS
      ? AdmobTestIds.iosRewarded
      : AdmobTestIds.androidRewarded;

  String? _resolvedBannerId() => resolveAdUnitId(
        configured: _bannerUnitId,
        testId: _bannerTestId,
        isRelease: kReleaseMode,
        useTestIds: Env.adsUseTestIds,
      );
  String? _resolvedRewardedId() => resolveAdUnitId(
        configured: _rewardedUnitId,
        testId: _rewardedTestId,
        isRelease: kReleaseMode,
        useTestIds: Env.adsUseTestIds,
      );

  @override
  bool get isAvailable =>
      _supportedPlatform && _sdkInitialized && _canRequestAds;

  @override
  Future<void> initialize() async {
    if (!_supportedPlatform || _sdkInitialized || _initializing) return;
    _initializing = true;
    try {
      // 1) UMP 同意情報を更新（地域判定は Google 側。独自実装しない）
      final consentDone = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          try {
            // 2) 必要なら同意フォームを表示（不要地域では即戻る）
            final formDone = Completer<void>();
            ConsentForm.loadAndShowConsentFormIfRequired((formError) {
              if (formError != null) {
                debugPrint('[ads] consent form: ${formError.errorCode}');
              }
              formDone.complete();
            });
            await formDone.future;
          } finally {
            consentDone.complete();
          }
        },
        (error) {
          // 同意情報の更新失敗＝広告なしで継続（アプリは止めない）
          debugPrint('[ads] consent update failed: ${error.errorCode}');
          consentDone.complete();
        },
      );
      await consentDone.future;

      // 3) canRequestAds を確認してから SDK を初期化する
      _canRequestAds = await ConsentInformation.instance.canRequestAds();
      _analytics.log(AppEvents.adConsentCompleted,
          properties: {'can_request_ads': _canRequestAds});
      if (_canRequestAds) {
        await MobileAds.instance.initialize();
        _sdkInitialized = true;
      }
    } catch (e) {
      debugPrint('[ads] initialize failed: ${e.runtimeType}');
    } finally {
      _initializing = false;
    }
  }

  @override
  Future<void> requestAttIfNeeded() async {
    // iOS のみ・notDetermined のときだけ（拒否/restricted でも利用可能）。
    if (!Platform.isIOS || _attRequested) return;
    _attRequested = true;
    try {
      final status =
          await AppTrackingTransparency.trackingAuthorizationStatus;
      if (status == TrackingStatus.notDetermined) {
        final result =
            await AppTrackingTransparency.requestTrackingAuthorization();
        _analytics.log(AppEvents.attStatusUpdated,
            properties: {'status': result.name});
      }
    } catch (e) {
      debugPrint('[ads] ATT request failed: ${e.runtimeType}');
    }
  }

  @override
  Future<bool> isPrivacyOptionsRequired() async {
    if (!_supportedPlatform) return false;
    try {
      final status = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      return status == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> showPrivacyOptionsForm() async {
    if (!_supportedPlatform) return;
    _analytics.log(AppEvents.privacyOptionsOpened);
    final done = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((formError) {
      if (formError != null) {
        debugPrint('[ads] privacy options: ${formError.errorCode}');
      }
      done.complete();
    });
    await done.future;
  }

  @override
  Future<Widget?> createBanner({required double width}) async {
    if (!isAvailable) return null;
    final unitId = _resolvedBannerId();
    if (unitId == null) return null;
    try {
      // Anchored Adaptive Banner（幅に合わせた高さ・SafeArea は配置側）
      final size =
          await AdSize.getLargeAnchoredAdaptiveBannerAdSizeWithOrientation(
              Orientation.portrait, width.truncate());
      if (size == null) return null;
      final completer = Completer<BannerAd?>();
      final banner = BannerAd(
        adUnitId: unitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            _analytics.log(AppEvents.bannerLoaded);
            completer.complete(ad as BannerAd);
          },
          onAdFailedToLoad: (ad, error) {
            // 失敗時は非表示で継続（無限再試行しない）
            ad.dispose();
            debugPrint('[ads] banner load failed: ${error.code}');
            completer.complete(null);
          },
        ),
      );
      await banner.load();
      final loaded = await completer.future;
      if (loaded == null) return null;
      _banners.add(loaded);
      return SizedBox(
        width: size.width.toDouble(),
        height: size.height.toDouble(),
        child: AdWidget(ad: loaded),
      );
    } catch (e) {
      debugPrint('[ads] banner error: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<RewardedAdOutcome> showRewarded({required String sessionId}) async {
    if (!isAvailable) return RewardedAdOutcome.unavailable;
    final unitId = _resolvedRewardedId();
    if (unitId == null) return RewardedAdOutcome.unavailable;
    try {
      final loadCompleter = Completer<RewardedAd?>();
      await RewardedAd.load(
        adUnitId: unitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) => loadCompleter.complete(ad),
          onAdFailedToLoad: (error) {
            debugPrint('[ads] rewarded load failed: ${error.code}');
            loadCompleter.complete(null);
          },
        ),
      );
      final ad = await loadCompleter.future;
      if (ad == null) return RewardedAdOutcome.failed;
      _rewarded = ad;

      // SSV: opaque session ID のみ（user_id・メールは載せない）
      await ad.setServerSideOptions(
          ServerSideVerificationOptions(customData: sessionId));

      var earned = false;
      final dismissed = Completer<void>();
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          _rewarded = null;
          dismissed.complete();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          ad.dispose();
          _rewarded = null;
          debugPrint('[ads] rewarded show failed: ${error.code}');
          if (!dismissed.isCompleted) dismissed.complete();
        },
      );
      _analytics.log(AppEvents.rewardedShown);
      await ad.show(onUserEarnedReward: (ad, reward) {
        // ここでは DB 付与しない（SSV がサーバー側で確定する）
        earned = true;
        _analytics.log(AppEvents.rewardedEarnedClient);
      });
      await dismissed.future;
      return earned ? RewardedAdOutcome.earned : RewardedAdOutcome.dismissed;
    } catch (e) {
      debugPrint('[ads] rewarded error: ${e.runtimeType}');
      return RewardedAdOutcome.failed;
    }
  }

  @override
  Future<void> disposeAllAds() async {
    // Premium化・logout・account switch 時に全広告を破棄する。
    for (final b in _banners) {
      try {
        await b.dispose();
      } catch (_) {}
    }
    _banners.clear();
    try {
      await _rewarded?.dispose();
    } catch (_) {}
    _rewarded = null;
  }
}
