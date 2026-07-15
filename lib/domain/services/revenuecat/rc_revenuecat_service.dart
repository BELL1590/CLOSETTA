import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../../config/env.dart';
import '../../../data/models/subscription_state.dart';
import 'revenuecat_service.dart';

/// 本番 RevenueCat 連携（purchases_flutter・Phase PROD-2）。
///
/// - iOS / Android のみ有効。キー未設定・未対応プラットフォームでは isAvailable=false
///   となり、UI は「価格情報を取得できませんでした」＋購入CTA disabled に退避する。
/// - Premium 判定は entitlement.active（商品ID一致ではなく）で行う。
/// - ログには秘密情報（レシート・注文ID・CustomerInfo 全文）を出さない。
class RcRevenueCatService implements RevenueCatService {
  bool _configured = false;
  String? _appUserId;
  final Map<String, Package> _packageByPlanId = {};
  void Function(CustomerInfo)? _listener;

  String get _entitlementId => Env.revenueCatPremiumEntitlementId;

  String get _apiKey {
    if (Platform.isIOS) return Env.revenueCatIosKey;
    if (Platform.isAndroid) return Env.revenueCatAndroidKey;
    return '';
  }

  @override
  bool get isAvailable =>
      (Platform.isIOS || Platform.isAndroid) && _apiKey.isNotEmpty;

  @override
  Future<void> configure({required String appUserId}) async {
    if (!isAvailable) return;
    // 既に別ユーザーで初期化済みならアカウント切替（logIn）。
    if (_configured) {
      if (_appUserId != appUserId) await logIn(appUserId);
      return;
    }
    try {
      final config = PurchasesConfiguration(_apiKey)..appUserID = appUserId;
      await Purchases.configure(config);
      _configured = true;
      _appUserId = appUserId;
      debugPrint('[rc] configured (platform ok)');
    } on PlatformException catch (e) {
      // キー値はログに出さない（コードのみ）。
      debugPrint('[rc] configure failed: ${_codeOf(e)}');
    } catch (_) {
      debugPrint('[rc] configure failed (unknown)');
    }
  }

  @override
  Future<void> logIn(String appUserId) async {
    if (!isAvailable || !_configured) return;
    try {
      await Purchases.logIn(appUserId);
      _appUserId = appUserId;
    } on PlatformException catch (e) {
      debugPrint('[rc] logIn failed: ${_codeOf(e)}');
    }
  }

  @override
  Future<void> logOut() async {
    if (!isAvailable || !_configured) return;
    try {
      await Purchases.logOut();
      _appUserId = null;
    } on PlatformException catch (e) {
      // 匿名IDなど「既にログアウト状態」はエラーにしない。
      debugPrint('[rc] logOut noop/failed: ${_codeOf(e)}');
    }
  }

  @override
  Future<List<RcPlan>> getPlans() async {
    if (!isAvailable || !_configured) return const [];
    try {
      final offerings = await Purchases.getOfferings();
      final current = offerings.current;
      if (current == null) return const [];
      _packageByPlanId.clear();
      final plans = <RcPlan>[];
      for (final pkg in current.availablePackages) {
        final id = _planIdOf(pkg.packageType);
        if (id == null) continue; // 月額・年額以外は Paywall に出さない
        _packageByPlanId[id] = pkg;
        plans.add(RcPlan(
          id: id,
          title: id == 'annual' ? '年額' : '月額',
          // 価格はストア取得のローカライズ済み文字列（ハードコードしない）。
          priceString: pkg.storeProduct.priceString,
          periodLabel: id == 'annual' ? '1年ごとに更新' : '毎月更新',
        ));
      }
      // 月額→年額の順で安定表示。
      plans.sort((a, b) => a.isMonthly ? -1 : 1);
      return plans;
    } on PlatformException catch (e) {
      debugPrint('[rc] getOfferings failed: ${_codeOf(e)}');
      return const [];
    }
  }

  @override
  Future<PurchaseResult> purchase(RcPlan plan) async {
    if (!isAvailable || !_configured) {
      return const PurchaseResult(PurchaseOutcome.configuration);
    }
    final pkg = _packageByPlanId[plan.id];
    if (pkg == null) {
      return const PurchaseResult(PurchaseOutcome.productUnavailable);
    }
    try {
      final info = await Purchases.purchasePackage(pkg);
      final state = _stateFrom(info);
      // 購入レスポンスだけで無条件 Premium にしない（entitlement を必ず確認）。
      return PurchaseResult(
        state.isActivePremium
            ? PurchaseOutcome.success
            : PurchaseOutcome.pending,
        state: state,
      );
    } on PlatformException catch (e) {
      return PurchaseResult(_outcomeFrom(e));
    } catch (_) {
      return const PurchaseResult(PurchaseOutcome.unknown);
    }
  }

  @override
  Future<PurchaseResult> restore() async {
    if (!isAvailable || !_configured) {
      return const PurchaseResult(PurchaseOutcome.configuration);
    }
    try {
      final info = await Purchases.restorePurchases();
      final state = _stateFrom(info);
      return PurchaseResult(
        state.isActivePremium
            ? PurchaseOutcome.success
            : PurchaseOutcome.noEntitlement,
        state: state,
      );
    } on PlatformException catch (e) {
      return PurchaseResult(_outcomeFrom(e));
    } catch (_) {
      return const PurchaseResult(PurchaseOutcome.unknown);
    }
  }

  @override
  Future<SubscriptionState> currentState() async {
    if (!isAvailable || !_configured) return SubscriptionState.free;
    try {
      final info = await Purchases.getCustomerInfo();
      return _stateFrom(info);
    } on PlatformException catch (e) {
      debugPrint('[rc] getCustomerInfo failed: ${_codeOf(e)}');
      return SubscriptionState.free;
    }
  }

  @override
  void listen(void Function(SubscriptionState) onChanged) {
    if (!isAvailable || !_configured || _listener != null) return;
    _listener = (CustomerInfo info) => onChanged(_stateFrom(info));
    Purchases.addCustomerInfoUpdateListener(_listener!);
  }

  @override
  void dispose() {
    final l = _listener;
    if (l != null) {
      Purchases.removeCustomerInfoUpdateListener(l);
      _listener = null;
    }
  }

  // ---- 変換ヘルパ ----

  String? _planIdOf(PackageType type) {
    switch (type) {
      case PackageType.monthly:
        return 'monthly';
      case PackageType.annual:
        return 'annual';
      default:
        return null;
    }
  }

  SubscriptionState _stateFrom(CustomerInfo info) {
    final ent = info.entitlements.active[_entitlementId];
    if (ent == null || !ent.isActive) {
      return SubscriptionState(managementUrl: info.managementURL);
    }
    return SubscriptionState(
      isActivePremium: true,
      expiresAt: ent.expirationDate == null
          ? null
          : DateTime.tryParse(ent.expirationDate!),
      willRenew: ent.willRenew,
      productIdentifier: ent.productIdentifier,
      store: ent.store.name,
      periodType: ent.periodType.name,
      managementUrl: info.managementURL,
    );
  }

  PurchaseOutcome _outcomeFrom(PlatformException e) {
    final code = PurchasesErrorHelper.getErrorCode(e);
    switch (code) {
      case PurchasesErrorCode.purchaseCancelledError:
        return PurchaseOutcome.cancelled;
      case PurchasesErrorCode.paymentPendingError:
        return PurchaseOutcome.pending;
      case PurchasesErrorCode.networkError:
        return PurchaseOutcome.network;
      case PurchasesErrorCode.storeProblemError:
        return PurchaseOutcome.storeUnavailable;
      case PurchasesErrorCode.productNotAvailableForPurchaseError:
        return PurchaseOutcome.productUnavailable;
      case PurchasesErrorCode.purchaseNotAllowedError:
        return PurchaseOutcome.notAllowed;
      case PurchasesErrorCode.productAlreadyPurchasedError:
        return PurchaseOutcome.alreadyOwned;
      case PurchasesErrorCode.configurationError:
        return PurchaseOutcome.configuration;
      default:
        return PurchaseOutcome.unknown;
    }
  }

  String _codeOf(PlatformException e) {
    try {
      return PurchasesErrorHelper.getErrorCode(e).name;
    } catch (_) {
      return 'unknown';
    }
  }
}
