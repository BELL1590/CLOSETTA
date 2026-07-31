import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../data/models/subscription_state.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/revenuecat/revenuecat_service.dart';
import '../../legal/legal_content.dart';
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

  /// Paywall 起点（reason 文字列）に応じた見出し・説明。
  (String, String) _reasonCopy(String? reason) {
    final r = reason ?? '';
    if (r.contains('メモ')) {
      return ('購入メモをもっと保存できます', 'Premiumなら200件まで管理できます');
    }
    if (r.contains('AI') || r.contains('クレジット')) {
      return ('AIコーデをもっと楽しめます', 'PremiumならAI利用枠が増えます');
    }
    if (r.contains('通知')) {
      return ('自分に合わせて通知をカスタマイズ', 'Premiumなら通知時間や種類を細かく設定できます');
    }
    if (r.contains('共有') || r.contains('テンプレート')) {
      return ('すべての共有テンプレートを利用できます', '');
    }
    if (r.contains('クローゼット') || r.contains('登録') || r.contains('アイテム')) {
      return ('もっと服を登録できます', 'Premiumならクローゼットを1000件まで管理できます');
    }
    return ('CLOSETTA Premium', 'クローゼット管理をもっと快適に');
  }

  @override
  Widget build(BuildContext context) {
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-6）。
    // 起点 reason・購入スタブ・Premium 判定は共有する。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context);
    }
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
  static const _roseBenefits = <(String, String)>[
    ('クローゼット1000件', '手持ちの服をたっぷり登録できます'),
    ('購入メモ200件', '買いたいものをしっかり管理できます'),
    ('広告なし', '広告なしで快適に使えます'),
    ('AIコーデ利用枠アップ', ''),
    ('AI画像タグ付け上限アップ', ''),
    ('高度な通知設定', ''),
    ('全共有テンプレート', ''),
  ];

  Widget _buildRose(BuildContext context) {
    final colors = ref.watch(colorTokensProvider);
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final isPremium = profile?.isPremium ?? false;
    final (headline, sub) = _reasonCopy(widget.reason);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Premium'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: '閉じる',
          onPressed: () => context.pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          // ヘッダー（surfaceSoft・角丸24・控えめな装飾）
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                Icon(Icons.workspace_premium_outlined,
                    size: 36, color: colors.primaryDark),
                const SizedBox(height: 8),
                Text('CLOSETTA Premium',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: colors.textMain)),
                const SizedBox(height: 2),
                Text('服選びを、もっと自由に',
                    style:
                        TextStyle(fontSize: 13, color: colors.textSubtle)),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 起点に応じた説明
          Text(headline,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(sub,
                style: TextStyle(fontSize: 13, color: colors.textSubtle)),
          ],
          if (widget.reason != null) ...[
            const SizedBox(height: 8),
            Text(widget.reason!,
                style: TextStyle(fontSize: 12, color: colors.textSubtle)),
          ],
          const SizedBox(height: 16),

          // Premium 特典（確定分のみ・未実装特典は出さない）
          AppCard(
            child: Column(
              children: [
                for (final (title, desc) in _roseBenefits)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_circle,
                            color: colors.primary, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              if (desc.isNotEmpty)
                                Text(desc,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textSubtle)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (isPremium)
            // Premium 有効中：購入CTA・プランは出さず状態表示
            AppCard(
              child: Row(
                children: [
                  Icon(Icons.verified_outlined, color: colors.primaryDark),
                  const SizedBox(width: 10),
                  const Text('Premium利用中',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ],
              ),
            )
          else ...[
            // 月額 / 年額（価格はストア取得値。未接続・失敗時は取得不可を明示）
            Builder(builder: (context) {
              final offeringsAsync = ref.watch(offeringsProvider);
              final plans =
                  offeringsAsync.valueOrNull ?? const <RcPlan>[];
              RcPlan? planOf(String id) {
                for (final p in plans) {
                  if (p.id == id) return p;
                }
                return null;
              }

              final monthly = _rosePlanCard(colors, 'monthly', '月額',
                  '毎月更新', planOf('monthly'));
              final yearly = _rosePlanCard(colors, 'annual', '年額',
                  '1年ごとに更新', planOf('annual'));
              return LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 340;
                  if (narrow) {
                    return Column(children: [
                      monthly,
                      const SizedBox(height: 10),
                      yearly
                    ]);
                  }
                  return Row(children: [
                    Expanded(child: monthly),
                    const SizedBox(width: 12),
                    Expanded(child: yearly),
                  ]);
                },
              );
            }),
            const SizedBox(height: 12),
            AppButton(
              label: _busy ? '購入手続きを開いています' : 'Premiumを始める',
              loading: _busy,
              // プラン未選択・進行中は disabled（二重タップ防止）。
              onPressed:
                  (_selectedPlan == null || _busy) ? null : _purchase,
            ),
          ],
          const SizedBox(height: 8),

          // 購入復元（Free/Premium どちらでも利用可能）
          Center(
            child: TextButton(
              onPressed: _busy ? null : _restore,
              child: const Text('購入を復元'),
            ),
          ),
          const SizedBox(height: 8),

          // 自動更新・解約説明
          Text(
            '購入はApple IDまたはGoogle Playアカウントに請求されます。\n'
            '期間終了の24時間前までに解約しない限り、自動更新されます。\n'
            '解約はApp StoreまたはGoogle Playの定期購入設定から行えます。',
            style: TextStyle(
                fontSize: 11, height: 1.6, color: colors.textSubtle),
          ),
          const SizedBox(height: 8),

          // 利用規約 / プライバシー / 特商法（本番の法務ページへ・PROD-5）
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () =>
                    context.push(RouteNames.legal, extra: LegalDoc.terms),
                child: const Text('利用規約',
                    style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () =>
                    context.push(RouteNames.legal, extra: LegalDoc.privacy),
                child: const Text('プライバシーポリシー',
                    style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () =>
                    context.push(RouteNames.legal, extra: LegalDoc.tokushoho),
                child: const Text('特定商取引法に基づく表記',
                    style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const Divider(),
          const SizedBox(height: 8),
          Center(
            child: Text('今すぐ使いたいときは',
                style: TextStyle(color: colors.textSubtle)),
          ),
          const SizedBox(height: 8),
          RewardAdButton(
            placement: 'paywall_reward',
            onRewarded: () {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('広告視聴ありがとうございます。もう1回利用できます。')),
                );
                context.pop();
              }
            },
          ),
        ],
      ),
    );
  }

  /// Rose のプランカード（選択状態は枠＋チェック＋背景で表現）。
  /// [plan] が null（ストア未取得）なら選択不可＋価格取得不可表示。
  Widget _rosePlanCard(
      dynamic colors, String id, String label, String cycle, RcPlan? plan) {
    final available = plan != null;
    final selected = _selectedPlan == id && available;
    return Semantics(
      label: selected ? '$labelプラン 選択中' : '$labelプラン',
      button: true,
      child: GestureDetector(
        onTap: (available && !_busy)
            ? () => setState(() => _selectedPlan = id)
            : null,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected ? colors.selectedBackground : colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    Icon(Icons.check_circle,
                        size: 16, color: colors.primary),
                    const SizedBox(width: 4),
                  ],
                  Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 2),
              Text(available ? plan.periodLabel : cycle,
                  style:
                      TextStyle(fontSize: 11, color: colors.textSubtle)),
              const SizedBox(height: 6),
              // 価格はストア取得値。未取得なら取得不可を明示。
              Text(available ? plan.priceString : '価格情報を取得できませんでした',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: available ? 15 : 11,
                      fontWeight:
                          available ? FontWeight.w800 : FontWeight.w400,
                      color: available ? colors.textMain : colors.textSubtle)),
            ],
          ),
        ),
      ),
    );
  }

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
