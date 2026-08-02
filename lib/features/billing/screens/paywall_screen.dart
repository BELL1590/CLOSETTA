import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/subscription_state.dart';
import '../../../data/models/user_profile.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/revenuecat/revenuecat_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../ads/widgets/reward_ad_button.dart';
import '../../legal/legal_content.dart';
import '../paywall_reason.dart';
import '../premium_benefits.dart';
import '../widgets/paywall_parts.dart';
import 'premium_success_screen.dart';

/// Paywall の進行状態（二重操作防止・表示分岐用）。
enum _Stage { idle, purchasing, restoring, syncing }

/// PaywallScreen（Phase UI-8）。
///
/// - 価格は RevenueCat / ストア取得値のみ表示（ハードコード・換算・割引計算なし）
/// - Premium 特典は実装上確定している内容だけ（[PremiumBenefits]）
/// - RevenueCat 成功だけで完了画面へ進まず、Supabase の plan 反映を確認する
/// - Premium ユーザーには購入CTA・リワード広告を出さない
class PaywallScreen extends ConsumerStatefulWidget {
  final String? reason;
  const PaywallScreen({super.key, this.reason});

  /// Premium 反映確認のリトライ回数（無限待機しない・§12）。
  static const int syncAttempts = 3;

  /// 反映確認の間隔。
  static const Duration syncRetryDelay = Duration(milliseconds: 700);

  static const purchaseButtonKey = Key('paywallPurchase');
  static const restoreButtonKey = Key('paywallRestore');
  static const offeringRetryKey = Key('paywallOfferingRetry');
  static const pendingNoticeKey = Key('paywallPendingNotice');
  static const syncNoticeKey = Key('paywallSyncNotice');
  static const premiumActiveKey = Key('paywallPremiumActive');
  static const rewardSectionKey = Key('paywallRewardSection');
  static const errorTextKey = Key('paywallErrorText');

  /// 失敗種別 → 画面文言（注文ID・レシート・product ID は出さない・§11）。
  static String purchaseErrorText(PurchaseOutcome o) {
    switch (o) {
      case PurchaseOutcome.network:
        return '通信環境を確認して、もう一度お試しください';
      case PurchaseOutcome.storeUnavailable:
      case PurchaseOutcome.productUnavailable:
      case PurchaseOutcome.configuration:
        return '現在、購入手続きを開始できません';
      case PurchaseOutcome.notAllowed:
        return 'この端末では購入が許可されていません';
      case PurchaseOutcome.alreadyOwned:
        return 'すでに購入済みです。「購入を復元」をお試しください';
      default:
        return '購入できませんでした。もう一度お試しください';
    }
  }

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  /// 選択中のプラン id（'monthly' / 'annual'。null=未選択）。
  String? _selectedPlan;

  /// Offering 取得後に一度だけ初期選択したか（rebuild でユーザー選択を戻さない）。
  bool _seededSelection = false;

  _Stage _stage = _Stage.idle;

  /// 購入が保留になった（完了画面へ進まない・§10）。
  bool _pending = false;

  /// RevenueCat は成功したが、Supabase の plan 反映を確認できていない（§12）。
  bool _awaitingSync = false;
  PremiumSuccessSource? _awaitingSource;

  /// 画面内に出す失敗文言（技術情報は含めない）。
  String? _error;

  bool get _busy => _stage != _Stage.idle;

  @override
  void initState() {
    super.initState();
    // reason 本文は送らず、安全な分類だけを送る（§3）。
    ref.read(analyticsServiceProvider).log(
      AppEvents.paywallViewed,
      properties: {'reason': classifyPaywallReason(widget.reason).value},
    );
  }

  // ---- プラン選択 ----

  RcPlan? _planOf(List<RcPlan> plans, String? id) {
    if (id == null) return null;
    for (final p in plans) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Offering 取得後の初期選択（annual 優先）。ユーザー選択は上書きしない。
  void _seedSelection(List<RcPlan> plans) {
    if (plans.isEmpty) return;
    final current = _planOf(plans, _selectedPlan);
    if (_seededSelection && current != null) return;
    // 未初期化、または選択中プランが消えた場合だけ再選択する。
    final annual = _planOf(plans, 'annual');
    final monthly = _planOf(plans, 'monthly');
    final next = annual?.id ?? monthly?.id;
    if (next == _selectedPlan && _seededSelection) return;
    _seededSelection = true;
    // build 中の setState を避ける。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _selectedPlan = next);
    });
  }

  void _select(String id) {
    if (_busy || _selectedPlan == id) return;
    setState(() => _selectedPlan = id);
    ref.read(analyticsServiceProvider).log(
      AppEvents.paywallPlanSelected,
      properties: {'plan': id},
    );
  }

  // ---- Premium 反映確認 ----

  /// sync → profile 再取得 → plan == premium を有限回だけ確認する。
  Future<bool> _confirmPremium(ProviderContainer container) async {
    final sync = ref.read(subscriptionSyncRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    await sync.sync();
    for (var i = 0; i < PaywallScreen.syncAttempts; i++) {
      if (i > 0) {
        analytics.log(AppEvents.premiumSyncRetry);
        await Future<void>.delayed(PaywallScreen.syncRetryDelay);
        await sync.sync();
      }
      container.invalidate(currentProfileProvider);
      UserProfile? profile;
      try {
        profile = await container.read(currentProfileProvider.future);
      } catch (_) {
        profile = null;
      }
      if (profile?.isPremium == true) {
        analytics.log(AppEvents.premiumSyncConfirmed,
            properties: {'confirmed': true});
        return true;
      }
    }
    analytics
        .log(AppEvents.premiumSyncConfirmed, properties: {'confirmed': false});
    return false;
  }

  /// 反映確認 → 使用状況更新・広告破棄 → 完了画面。
  Future<void> _finishPremium(PremiumSuccessSource source) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final ads = ref.read(adsServiceProvider);
    setState(() {
      _stage = _Stage.syncing;
      _error = null;
    });
    try {
      final confirmed = await _confirmPremium(container);
      if (!mounted) return;
      if (!confirmed) {
        // 反映を確認できないうちは「Premiumになりました」と断定しない（§12）。
        setState(() {
          _awaitingSync = true;
          _awaitingSource = source;
        });
        return;
      }
      container.invalidate(usageSummaryProvider);
      // Premium 化：ロード済み広告を即 dispose（PROD-3 §14）。
      await ads.disposeAllAds();
      if (!mounted) return;
      setState(() {
        _awaitingSync = false;
        _awaitingSource = null;
      });
      context.pushReplacement(RouteNames.premiumSuccess, extra: source);
    } finally {
      if (mounted) setState(() => _stage = _Stage.idle);
    }
  }

  // ---- 購入・復元 ----

  Future<void> _purchase(List<RcPlan> plans) async {
    if (_busy || _awaitingSync) return;
    // 最新 Offering から選択プランを再解決する（消えていたら購入しない）。
    final plan = _planOf(plans, _selectedPlan);
    if (plan == null) return;
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    analytics.log(AppEvents.purchaseStarted, properties: {'plan': plan.id});
    setState(() {
      _stage = _Stage.purchasing;
      _error = null;
      _pending = false;
    });
    try {
      final result = await svc.purchase(plan);
      if (!mounted) return;
      switch (result.outcome) {
        case PurchaseOutcome.success:
          // 成功 analytics は RevenueCat 成功時に1回だけ。
          analytics.log(AppEvents.purchaseSucceeded);
          setState(() => _stage = _Stage.idle);
          await _finishPremium(PremiumSuccessSource.purchase);
          return;
        case PurchaseOutcome.cancelled:
          // ユーザーキャンセルはエラー扱いしない（選択プランは維持）。
          analytics.log(AppEvents.purchaseCancelled);
          break;
        case PurchaseOutcome.pending:
          setState(() => _pending = true);
          break;
        default:
          analytics.log(AppEvents.purchaseFailed,
              properties: {'outcome': result.outcome.name});
          setState(
              () => _error = PaywallScreen.purchaseErrorText(result.outcome));
      }
    } finally {
      if (mounted && _stage == _Stage.purchasing) {
        setState(() => _stage = _Stage.idle);
      }
    }
  }

  Future<void> _restore() async {
    if (_busy || _awaitingSync) return;
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    // RevenueCat が使えない環境では復元も実行しない（§6）。
    if (!svc.isAvailable) {
      setState(() => _error = '現在、購入手続きを開始できません');
      return;
    }
    analytics.log(AppEvents.restoreStarted);
    setState(() {
      _stage = _Stage.restoring;
      _error = null;
    });
    try {
      final result = await svc.restore();
      if (!mounted) return;
      switch (result.outcome) {
        case PurchaseOutcome.success:
          analytics.log(AppEvents.restoreSucceeded);
          setState(() => _stage = _Stage.idle);
          await _finishPremium(PremiumSuccessSource.restore);
          return;
        case PurchaseOutcome.noEntitlement:
          analytics.log(AppEvents.restoreNoPurchase);
          setState(() => _error = '復元できる購入が見つかりませんでした');
          break;
        default:
          analytics.log(AppEvents.restoreFailed,
              properties: {'outcome': result.outcome.name});
          setState(
              () => _error = PaywallScreen.purchaseErrorText(result.outcome));
      }
    } finally {
      if (mounted && _stage == _Stage.restoring) {
        setState(() => _stage = _Stage.idle);
      }
    }
  }

  Future<void> _openManagementUrl() async {
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final state = await svc.currentState();
    if (!state.hasManagementUrl) {
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('サブスクリプション管理はストアの設定から行えます')));
      }
      return;
    }
    analytics.log(AppEvents.subscriptionManagementOpened);
    final uri = Uri.tryParse(state.managementUrl!);
    // WebView は使わず OS の外部ブラウザ／ストアで開く（URLは表示・ログしない）。
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _close() {
    if (_busy) return;
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(RouteNames.home);
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(currentProfileProvider);
    return PopScope(
      // 購入・復元・反映確認中は閉じさせない（二重操作・事故防止）。
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        body: SafeArea(
          child: Column(
            children: [
              PaywallCloseBar(onClose: _busy ? null : _close),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.brand.screenPadding,
                    4,
                    DesignTokens.brand.screenPadding,
                    32,
                  ),
                  children: profileAsync.when(
                    // plan 取得中に Free 向け Paywall を一瞬でも見せない（§23）。
                    loading: () => const [_ProfileSkeleton()],
                    error: (_, __) => const [_ProfileError()],
                    data: (u) => (u?.isPremium == true)
                        ? _premiumActiveBody()
                        : _freeBody(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Premium 利用中（購入CTA・プランカード・リワード広告を出さない・§23）。
  List<Widget> _premiumActiveBody() => [
        Semantics(
          header: true,
          child: const Text(
            'Premiumをご利用中です',
            key: PaywallScreen.premiumActiveKey,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'ご利用中の内容は以下のとおりです。',
          style: TextStyle(
              fontSize: 13, height: 1.6, color: ClosettaBrand.textSecondary),
        ),
        const SizedBox(height: 20),
        AppCard(
          padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final b in PremiumBenefits.premiumHighlights)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check_circle,
                          size: 18, color: ClosettaBrand.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          b,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                            color: ClosettaBrand.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ClosettaPrimaryButton(label: '設定へ戻る', onPressed: _close),
        const SizedBox(height: 10),
        ClosettaSecondaryButton(
          label: 'サブスクリプションを管理',
          onPressed: _openManagementUrl,
        ),
        const SizedBox(height: 24),
        _legalSection(),
      ];

  /// プロフィール取得失敗（購入を開始させない）。
  List<Widget> _freeBody() {
    final offerings = ref.watch(offeringsProvider);
    final svc = ref.watch(revenueCatServiceProvider);
    final gap = DesignTokens.brand.sectionGap;
    final reason = widget.reason?.trim() ?? '';

    return [
      if (reason.isNotEmpty) ...[
        PaywallReasonCard(reason: reason),
        SizedBox(height: gap),
      ],
      const PaywallHero(),
      SizedBox(height: gap),
      const PaywallSectionTitle('無料プランとの違い'),
      const PaywallComparison(),
      SizedBox(height: gap),
      const PaywallSectionTitle('プランを選ぶ'),
      ...offerings.when(
        loading: () => _offeringLoading(),
        error: (_, __) => _offeringError(),
        data: (plans) => svc.isAvailable && plans.isNotEmpty
            ? _offeringPlans(plans)
            : _offeringUnavailable(),
      ),
      const SizedBox(height: 16),
      ..._purchaseSection(offerings.valueOrNull ?? const <RcPlan>[],
          available: svc.isAvailable),
      SizedBox(height: gap),
      _legalSection(),
      ..._rewardSection(),
    ];
  }

  List<Widget> _offeringLoading() => [
        Semantics(
          liveRegion: true,
          child: const Text(
            'プラン情報を読み込んでいます',
            style: TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary),
          ),
        ),
        const SizedBox(height: 10),
        const Row(
          children: [
            Expanded(child: PaywallPlanSkeleton()),
            SizedBox(width: 12),
            Expanded(child: PaywallPlanSkeleton()),
          ],
        ),
      ];

  List<Widget> _offeringError() => [
        PaywallNoticeCard(
          title: 'プラン情報を取得できませんでした',
          message: '通信状態を確認して、もう一度お試しください。',
          actions: [
            ClosettaSecondaryButton(
              key: PaywallScreen.offeringRetryKey,
              label: 'もう一度試す',
              onPressed: () => ref.invalidate(offeringsProvider),
            ),
          ],
        ),
      ];

  List<Widget> _offeringUnavailable() => [
        // 価格を推測しない。購入CTAも無効のままにする。
        const PaywallNoticeCard(
          title: '現在、購入手続きを開始できません',
          message: 'ストアの準備が整うと、プランと価格が表示されます。',
        ),
      ];

  List<Widget> _offeringPlans(List<RcPlan> plans) {
    _seedSelection(plans);
    final annual = _planOf(plans, 'annual');
    final cards = [
      for (final p in plans)
        PaywallPlanCard(
          key: PaywallPlanCard.cardKey(p.id),
          plan: p,
          selected: _selectedPlan == p.id,
          // annual が存在する場合のみ「おすすめ」を付ける（割引計算はしない）。
          recommended: annual != null && p.isAnnual,
          onTap: _busy ? null : () => _select(p.id),
        ),
    ];

    return [
      LayoutBuilder(builder: (context, constraints) {
        // 狭い画面では縦に積む（横スクロール・押し込みを避ける）。
        if (constraints.maxWidth < 380 || cards.length == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                cards[i],
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        );
      }),
    ];
  }

  List<Widget> _purchaseSection(List<RcPlan> plans, {required bool available}) {
    final selected = _planOf(plans, _selectedPlan);
    final canPurchase =
        available && selected != null && !_busy && !_awaitingSync;
    final label = _stage == _Stage.purchasing
        ? '購入手続きを開いています…'
        : (selected == null ? 'プランを選択してください' : 'Premiumを始める');

    return [
      if (_pending) ...[
        const PaywallNoticeCard(
          key: PaywallScreen.pendingNoticeKey,
          title: '購入手続きが保留中です',
          message: 'ストアで手続きが完了するとPremiumが反映されます。',
        ),
        const SizedBox(height: 16),
      ],
      if (_awaitingSync) ...[
        PaywallNoticeCard(
          key: PaywallScreen.syncNoticeKey,
          title: '購入は完了しています',
          message: 'Premiumの反映に少し時間がかかっています。',
          actions: [
            ClosettaPrimaryButton(
              label: 'もう一度確認',
              loading: _stage == _Stage.syncing,
              onPressed: _busy
                  ? null
                  : () => _finishPremium(
                      _awaitingSource ?? PremiumSuccessSource.purchase),
            ),
            const SizedBox(height: 10),
            ClosettaSecondaryButton(
              label: '設定へ戻る',
              onPressed: _busy ? null : _close,
            ),
          ],
        ),
        const SizedBox(height: 16),
      ] else ...[
        if (_stage == _Stage.syncing)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: const Text(
                'Premiumを反映しています',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary),
              ),
            ),
          ),
        ClosettaPrimaryButton(
          key: PaywallScreen.purchaseButtonKey,
          label: label,
          loading: _stage == _Stage.purchasing || _stage == _Stage.syncing,
          onPressed: canPurchase ? () => _purchase(plans) : null,
        ),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            key: PaywallScreen.restoreButtonKey,
            // RevenueCat が使えない環境では復元も無効（§6）。
            onPressed: (_busy || !available || _awaitingSync) ? null : _restore,
            child: const Text('購入を復元'),
          ),
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: 4),
        Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            key: PaywallScreen.errorTextKey,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ClosettaBrand.primary,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _legalSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'サブスクリプションは選択した期間ごとに自動更新されます。\n'
          '解約は各ストアのアカウント設定から行えます。',
          style: TextStyle(
              fontSize: 12, height: 1.7, color: ClosettaBrand.textSecondary),
        ),
        const SizedBox(height: 12),
        // 折り返せるリンク列（WebView は使わず既存の法務画面へ push）。
        Wrap(
          spacing: 4,
          runSpacing: 0,
          children: [
            for (final doc in LegalDoc.values)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => context.push(RouteNames.legal, extra: doc),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(doc.title, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ],
    );
  }

  /// リワード広告（Free かつ広告が許可されている場合のみ・購入CTAより下・§16）。
  List<Widget> _rewardSection() {
    final allowed = ref.watch(adsAllowedProvider);
    if (!allowed || _awaitingSync) return const [];
    return [
      SizedBox(height: DesignTokens.brand.sectionGap),
      const Divider(height: 1, color: ClosettaBrand.border),
      const SizedBox(height: 20),
      AppCard(
        key: PaywallScreen.rewardSectionKey,
        padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '1回だけ使いたいとき',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: ClosettaBrand.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              '広告を視聴すると、AIクレジットを1回分追加できます',
              style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: ClosettaBrand.textSecondary),
            ),
            const SizedBox(height: 12),
            RewardAdButton(
              placement: 'paywall_reward',
              label: '広告を見て1回分追加',
              // 残高増加を確認できたときだけ呼ばれる（§17）。
              onRewarded: () {
                if (!mounted) return;
                if (context.canPop()) context.pop();
              },
            ),
          ],
        ),
      ),
    ];
  }
}

/// プロフィール取得中の骨組み（Free 向け Paywall を先に見せない）。
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 120,
          decoration: BoxDecoration(
            color: ClosettaBrand.secondarySurface,
            borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          height: 180,
          decoration: BoxDecoration(
            color: ClosettaBrand.secondarySurface,
            borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
          ),
        ),
      ],
    );
  }
}

/// プロフィール取得失敗（購入を開始させない）。
class _ProfileError extends StatelessWidget {
  const _ProfileError();

  @override
  Widget build(BuildContext context) {
    return const PaywallNoticeCard(
      title: 'ご利用状況を確認できませんでした',
      message: '通信状態を確認して、もう一度お試しください。',
    );
  }
}
