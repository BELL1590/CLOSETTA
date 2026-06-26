import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/services/ads_service.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/section_card.dart';

/// PaywallScreen（仕様書 6.15 / 12.2）
/// Free制限到達理由・Premium訴求・広告で一時解放
class PaywallScreen extends ConsumerStatefulWidget {
  final String? reason;
  const PaywallScreen({super.key, this.reason});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  bool _watchingAd = false;

  static const _benefits = [
    '広告なし',
    '服・小物登録無制限',
    'AIコーデ提案回数アップ',
    '詳細診断',
    '7日間コーデ',
    '金額分析',
    'SNS共有カード',
  ];

  @override
  void initState() {
    super.initState();
    AnalyticsService.log(AnalyticsEvents.paywallViewed,
        properties: {'reason': widget.reason ?? ''});
  }

  Future<void> _watchRewardAd() async {
    setState(() => _watchingAd = true);
    try {
      final success =
          await AdsService.showRewardedAd(placement: 'paywall_reward');
      if (success) {
        // リワードクレジット付与（当日利用回数+1相当）
        await ref.read(userRepositoryProvider).grantRewardCredit();
        ref.invalidate(creditBalanceProvider);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('広告視聴ありがとうございます。もう1回利用できます。')),
          );
          context.pop();
        }
      }
    } finally {
      if (mounted) setState(() => _watchingAd = false);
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
            SectionCard(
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

          SectionCard(
            child: Column(
              children: _benefits
                  .map((b) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle,
                                color: AppColors.success, size: 20),
                            const SizedBox(width: 10),
                            Text(b,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 20),

          // プラン（v1は課金スタブ）
          Row(
            children: [
              Expanded(child: _planCard('月額', '¥480', '/月', false)),
              const SizedBox(width: 12),
              Expanded(child: _planCard('年額', '¥3,800', '/年', true)),
            ],
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () {
              AnalyticsService.log(AnalyticsEvents.subscriptionStarted);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('v1では課金はスタブです。設定からPremiumを切替できます。')),
              );
            },
            child: const Text('Premiumを始める'),
          ),
          const SizedBox(height: 20),

          const Divider(),
          const SizedBox(height: 8),
          const Center(
            child: Text('今すぐ使いたいときは',
                style: TextStyle(color: AppColors.textSub)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _watchingAd ? null : _watchRewardAd,
            icon: _watchingAd
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_circle_outline),
            label: const Text('広告を見てもう1回利用する'),
          ),
        ],
      ),
    );
  }

  Widget _planCard(String label, String price, String unit, bool recommended) {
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
          Text(label, style: const TextStyle(color: AppColors.textSub)),
          const SizedBox(height: 4),
          Text(price,
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800)),
          Text(unit,
              style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
        ],
      ),
    );
  }
}
