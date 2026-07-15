import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../domain/services/analytics_service.dart';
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

  /// Rose Paywall のプラン選択状態（月額/年額。null=未選択）。
  String? _selectedPlan;

  /// 既存の課金スタブ（v1）。本番購入と誤認させない既存文言を共有する。
  void _purchaseStub() {
    ref.read(analyticsServiceProvider).log(AppEvents.subscriptionStarted);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('v1では課金はスタブです。設定からPremiumを切替できます。')),
    );
  }

  /// 復元も同じスタブ案内（復元処理は未実装のため成功と誤認させない）。
  void _restoreStub() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('v1では課金はスタブです。設定からPremiumを切替できます。')),
    );
  }

  /// 法務リンクは既存の安全な案内（準備中 SnackBar）に従う。
  void _legalPlaceholder(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label は準備中です')),
    );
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
          // 価格はハードコードしない（RevenueCat 未接続・UI-8 文言監査）。
          // 未取得であることを明示し、本番接続後に商品モデルの価格へ差し替える。
          Row(
            children: [
              Expanded(child: _planCard('月額', '毎月更新', false)),
              const SizedBox(width: 12),
              Expanded(child: _planCard('年額', '1年ごとに更新', true)),
            ],
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Premiumを始める',
            onPressed: () {
              ref
                  .read(analyticsServiceProvider)
                  .log(AppEvents.subscriptionStarted);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('v1では課金はスタブです。設定からPremiumを切替できます。')),
              );
            },
          ),
          const SizedBox(height: 20),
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
            // 月額 / 年額（価格はハードコードしない。未接続時は取得不可を明示）
            LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 340;
                final monthly = _rosePlanCard(colors, 'monthly', '月額', '毎月更新');
                final yearly = _rosePlanCard(colors, 'yearly', '年額', '1年ごとに更新');
                if (narrow) {
                  return Column(
                      children: [monthly, const SizedBox(height: 10), yearly]);
                }
                return Row(children: [
                  Expanded(child: monthly),
                  const SizedBox(width: 12),
                  Expanded(child: yearly),
                ]);
              },
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Premiumを始める',
              onPressed: _selectedPlan == null ? null : _purchaseStub,
            ),
          ],
          const SizedBox(height: 8),

          // 購入復元（Free/Premium どちらでも利用可能）
          Center(
            child: TextButton(
              onPressed: _restoreStub,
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

          // 利用規約 / プライバシー（既存の安全な案内に従う）
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => _legalPlaceholder('利用規約'),
                child: const Text('利用規約',
                    style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () => _legalPlaceholder('プライバシーポリシー'),
                child: const Text('プライバシーポリシー',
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
  Widget _rosePlanCard(
      dynamic colors, String id, String label, String cycle) {
    final selected = _selectedPlan == id;
    return Semantics(
      label: selected ? '$labelプラン 選択中' : '$labelプラン',
      button: true,
      child: GestureDetector(
        onTap: () => setState(() => _selectedPlan = id),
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
              Text(cycle,
                  style:
                      TextStyle(fontSize: 11, color: colors.textSubtle)),
              const SizedBox(height: 6),
              // 価格は Offering / 商品モデルから取得する。未接続の現状は明示。
              Text('価格情報を取得できませんでした',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 11, color: colors.textSubtle)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _planCard(String label, String cycle, bool recommended) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: recommended ? AppColors.primary : AppColors.border,
          width: recommended ? 2 : 1,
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
          Text(label,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(cycle,
              style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
          const SizedBox(height: 6),
          // 価格は Offering / 商品モデルから取得する。未接続の現状は明示。
          const Text('価格情報を取得できませんでした',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppColors.textSub)),
        ],
      ),
    );
  }
}
