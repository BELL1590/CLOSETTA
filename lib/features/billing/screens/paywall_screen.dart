import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/subscription_state.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/revenuecat/revenuecat_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../ads/widgets/reward_ad_button.dart';

/// PaywallScreen：Free制限到達理由・Premium訴求・広告で一時解放
class PaywallScreen extends ConsumerStatefulWidget {
  final String? reason;
  const PaywallScreen({super.key, this.reason});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  // v1 で確定している特典のみ表示する（UI-8 文言監査）。
  // 「無制限」「週間（7日間）コーデ」「診断」「金額分析」等の未確定・
  // 非表示対象の文言は出さない（Free 30 / Premium 1000・メモ 20 / 200）。
  static const _benefits = [
    '広告なし',
    'クローゼット登録1000件',
    '購入メモ200件',
    'AIコーデ提案回数アップ',
    'SNS共有カード',
  ];

  @override
  void initState() {
    super.initState();
    ref.read(analyticsServiceProvider).log(AppEvents.paywallViewed,
        properties: {'reason': widget.reason ?? ''});
  }

  /// Rose Paywall のプラン選択状態（monthly/annual。null=未選択）。
  String? _selectedPlan;

  /// 購入・復元の進行中（二重タップ防止・CTA disabled）。
  bool _busy = false;

  /// 購入成功・復元後に Supabase を明示同期し、上限/広告/プロフィールを更新。
  Future<void> _syncAndRefresh() async {
    final sync = ref.read(subscriptionSyncRepositoryProvider);
    final ads = ref.read(adsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    await sync.sync();
    // Premium 化：ロード済み広告を即 dispose（PROD-3 §14）
    await ads.disposeAllAds();
    // plan（currentProfile）・使用状況・広告状態を最新化。
    container.invalidate(currentProfileProvider);
    container.invalidate(usageSummaryProvider);
  }

  /// 選択プランを購入する（RevenueCat）。成功のみ Premium 反映＋同期。
  Future<void> _purchase() async {
    final planId = _selectedPlan;
    if (planId == null || _busy) return;
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final plans = ref.read(offeringsProvider).valueOrNull ?? const <RcPlan>[];
    RcPlan? plan;
    for (final p in plans) {
      if (p.id == planId) plan = p;
    }
    if (plan == null) return;
    analytics.log(AppEvents.purchaseStarted);
    setState(() => _busy = true);
    try {
      final result = await svc.purchase(plan);
      if (!mounted) return;
      switch (result.outcome) {
        case PurchaseOutcome.success:
          analytics.log(AppEvents.purchaseSucceeded);
          await _syncAndRefresh();
          if (!mounted) return;
          messenger.showSnackBar(const SnackBar(
              content: Text('購入は完了しました。Premiumの反映を確認しています')));
          context.pop();
          return;
        case PurchaseOutcome.cancelled:
          // ユーザーキャンセルはエラー扱いしない（SnackBarなし）。
          analytics.log(AppEvents.purchaseCancelled);
          break;
        case PurchaseOutcome.pending:
          messenger.showSnackBar(const SnackBar(
              content: Text('購入手続きが保留中です。ストアで完了すると反映されます。')));
          break;
        default:
          analytics.log(AppEvents.purchaseFailed);
          messenger.showSnackBar(SnackBar(
              content: Text(_purchaseErrorText(result.outcome))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 購入を復元する（ユーザー操作時のみ）。
  Future<void> _restore() async {
    if (_busy) return;
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    analytics.log(AppEvents.restoreStarted);
    setState(() => _busy = true);
    try {
      final result = await svc.restore();
      if (!mounted) return;
      switch (result.outcome) {
        case PurchaseOutcome.success:
          analytics.log(AppEvents.restoreSucceeded);
          await _syncAndRefresh();
          if (!mounted) return;
          messenger.showSnackBar(
              const SnackBar(content: Text('購入を復元しました')));
          context.pop();
          return;
        case PurchaseOutcome.noEntitlement:
          analytics.log(AppEvents.restoreNoPurchase);
          messenger.showSnackBar(const SnackBar(
              content: Text('復元できる購入が見つかりませんでした')));
          break;
        default:
          analytics.log(AppEvents.restoreFailed);
          messenger.showSnackBar(SnackBar(
              content: Text(_purchaseErrorText(result.outcome))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 失敗種別 → 画面文言（秘密情報・注文ID・レシートは出さない）。
  String _purchaseErrorText(PurchaseOutcome o) {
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
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Premium'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.reason != null) ...[
            AppCard(
              color: AppColors.background,
              child: Row(
                children: [
                  const Icon(Icons.lock_outline, color: AppColors.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(widget.reason!,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          const Text('CLOSETTA Premium',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('毎日のコーデ選びを、もっと自由に。',
              style: TextStyle(color: AppColors.textSub)),
          const SizedBox(height: 20),
          AppCard(
            child: Column(
              children: _benefits
                  .map((b) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle,
                                color: AppColors.success, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(b,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 20),
          // 価格はストア取得値（RevenueCat Offering）。未取得なら取得不可を明示。
          Builder(builder: (context) {
            final plans =
                ref.watch(offeringsProvider).valueOrNull ?? const <RcPlan>[];
            RcPlan? planOf(String id) {
              for (final p in plans) {
                if (p.id == id) return p;
              }
              return null;
            }

            return Row(
              children: [
                Expanded(
                    child: _planCard('月額', 'monthly', '毎月更新',
                        planOf('monthly'), false)),
                const SizedBox(width: 12),
                Expanded(
                    child: _planCard('年額', 'annual', '1年ごとに更新',
                        planOf('annual'), true)),
              ],
            );
          }),
          const SizedBox(height: 12),
          AppButton(
            label: _busy ? '購入手続きを開いています' : 'Premiumを始める',
            loading: _busy,
            onPressed: (_selectedPlan == null || _busy) ? null : _purchase,
          ),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _restore,
              child: const Text('購入を復元'),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 8),
          const Center(
            child:
                Text('今すぐ使いたいときは', style: TextStyle(color: AppColors.textSub)),
          ),
          const SizedBox(height: 8),
          RewardAdButton(
            placement: 'paywall_reward',
            onRewarded: () {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('広告視聴ありがとうございます。もう1回利用できます。')),
                );
                context.pop();
              }
            },
          ),
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-6）----

  /// Rose で表示する Premium 特典（v1 で確定しているものだけ）。

  /// standard のプランカード（offerings 駆動・選択可能）。
  /// [plan] が null（未取得）なら選択不可＋価格取得不可表示。
  Widget _planCard(
      String label, String id, String cycle, RcPlan? plan, bool recommended) {
    final available = plan != null;
    final selected = _selectedPlan == id && available;
    return GestureDetector(
      onTap: (available && !_busy)
          ? () => setState(() => _selectedPlan = id)
          : null,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? AppColors.background : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: (selected || recommended)
                ? AppColors.primary
                : AppColors.border,
            width: (selected || recommended) ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            if (recommended)
              const Text('おすすめ',
                  style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700)),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  const Icon(Icons.check_circle,
                      size: 16, color: AppColors.primary),
                  const SizedBox(width: 4),
                ],
                Text(label,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 2),
            Text(available ? plan.periodLabel : cycle,
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textSub)),
            const SizedBox(height: 6),
            // 価格はストア取得値。未取得なら取得不可を明示。
            Text(available ? plan.priceString : '価格情報を取得できませんでした',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: available ? 15 : 11,
                    fontWeight:
                        available ? FontWeight.w800 : FontWeight.w400,
                    color: AppColors.textMain)),
          ],
        ),
      ),
    );
  }
}
