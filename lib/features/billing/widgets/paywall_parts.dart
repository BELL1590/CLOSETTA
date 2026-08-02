import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../domain/services/revenuecat/revenuecat_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../premium_benefits.dart';

/// Phase UI-8：Paywall の共通パーツ（固定ブランド）。

/// 画面上部の閉じるボタン（タップ領域48px以上・背景と地続き）。
class PaywallCloseBar extends StatelessWidget {
  const PaywallCloseBar({super.key, required this.onClose});

  static const closeKey = Key('paywallClose');

  /// 処理中は null（閉じさせない）。
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: '閉じる',
            child: IconButton(
              key: closeKey,
              onPressed: onClose,
              icon: const Icon(Icons.close),
              color: ClosettaBrand.textPrimary,
              tooltip: '閉じる',
              iconSize: 24,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

/// 制限到達理由の案内カード（危険色にしない・§3）。
class PaywallReasonCard extends StatelessWidget {
  const PaywallReasonCard({super.key, required this.reason});

  static const reasonKey = Key('paywallReason');

  final String reason;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: reasonKey,
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline,
              size: 20, color: ClosettaBrand.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              reason,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                fontWeight: FontWeight.w600,
                color: ClosettaBrand.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Premium ヒーロー（§4）。
class PaywallHero extends StatelessWidget {
  const PaywallHero({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'CLOSETTA Premium',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: ClosettaBrand.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '手持ちの服を、もっと自由に楽しむ',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.5,
              color: ClosettaBrand.primary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '登録上限やAIコーデの回数が増え、広告なしで利用できます',
            style: TextStyle(
              fontSize: 13,
              height: 1.6,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Free / Premium 比較（小型画面でも1機能1行の縦比較・横スクロールしない）。
class PaywallComparison extends StatelessWidget {
  const PaywallComparison({super.key});

  static const listKey = Key('paywallComparison');

  @override
  Widget build(BuildContext context) {
    final rows = PremiumBenefits.comparison;
    return AppCard(
      key: listKey,
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: 12),
              const Divider(height: 1, color: ClosettaBrand.border),
              const SizedBox(height: 12),
            ],
            _Row(benefit: rows[i]),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.benefit});

  final PremiumBenefit benefit;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${benefit.label}、無料 ${benefit.freeValue}、'
          'Premium ${benefit.premiumValue}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            benefit.label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Cell(
                  caption: '無料',
                  value: benefit.freeValue,
                  emphasized: false,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Cell(
                  caption: 'Premium',
                  value: benefit.premiumValue,
                  emphasized: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.caption,
    required this.value,
    required this.emphasized,
  });

  final String caption;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: emphasized
            ? ClosettaBrand.primarySoft
            : ClosettaBrand.secondarySurface,
        borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: emphasized
                  ? ClosettaBrand.primary
                  : ClosettaBrand.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            style: const TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// プランカード（月額 / 年額）。価格・期間はストア取得値のみ表示する。
class PaywallPlanCard extends StatelessWidget {
  const PaywallPlanCard({
    super.key,
    required this.plan,
    required this.selected,
    required this.onTap,
    this.recommended = false,
  });

  static Key cardKey(String id) => Key('paywallPlan:$id');

  final RcPlan plan;
  final bool selected;
  final bool recommended;
  final VoidCallback? onTap;

  /// 表示用のプラン名（id からの固定ラベル。価格由来の推測はしない）。
  static String labelOf(RcPlan plan) => plan.isAnnual ? '年額' : '月額';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: [
        labelOf(plan),
        plan.priceString,
        plan.periodLabel,
        if (selected) '選択中',
      ].join('、'),
      child: Material(
        color: selected ? ClosettaBrand.primarySoft : ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 96),
            decoration: BoxDecoration(
              borderRadius:
                  BorderRadius.circular(DesignTokens.brand.cardRadius),
              border: Border.all(
                color: selected ? ClosettaBrand.primary : ClosettaBrand.border,
                width: selected ? 2 : 1,
              ),
            ),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    // 選択状態は色だけでなくアイコンでも示す。
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: selected
                          ? ClosettaBrand.primary
                          : ClosettaBrand.disabled,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        labelOf(plan),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ),
                    if (recommended)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: ClosettaBrand.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'おすすめ',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // 価格はストア取得値をそのまま表示（税表記・換算を足さない）。
                Text(
                  plan.priceString,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 18,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  plan.periodLabel,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: ClosettaBrand.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// プランカードのスケルトン（Offering 読み込み中）。
class PaywallPlanSkeleton extends StatelessWidget {
  const PaywallPlanSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 108,
      decoration: BoxDecoration(
        color: ClosettaBrand.secondarySurface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
      ),
    );
  }
}

/// 画面内で使う軽い見出し。
class PaywallSectionTitle extends StatelessWidget {
  const PaywallSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: ClosettaBrand.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 情報カード（保留・反映未確認などの状態表示）。
class PaywallNoticeCard extends StatelessWidget {
  const PaywallNoticeCard({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.info_outline,
    this.actions = const [],
  });

  final String title;
  final String message;
  final IconData icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: AppCard(
        padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: ClosettaBrand.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      height: 1.4,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                color: ClosettaBrand.textSecondary,
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...actions,
            ],
          ],
        ),
      ),
    );
  }
}
