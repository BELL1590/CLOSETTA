import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';

/// リワード広告ボタン（v1は視聴成功をモック）
///
/// 視聴成功で reward_credits を +1 付与し、onRewarded を呼ぶ。
class RewardAdButton extends ConsumerStatefulWidget {
  final String placement;
  final String label;
  final VoidCallback? onRewarded;

  const RewardAdButton({
    super.key,
    required this.placement,
    this.label = '広告を見てもう1回利用する',
    this.onRewarded,
  });

  @override
  ConsumerState<RewardAdButton> createState() => _RewardAdButtonState();
}

class _RewardAdButtonState extends ConsumerState<RewardAdButton> {
  bool _loading = false;

  Future<void> _watch() async {
    setState(() => _loading = true);
    final analytics = ref.read(analyticsServiceProvider);
    final adsRepo = ref.read(analyticsRepositoryProvider);
    try {
      analytics.log(AppEvents.rewardAdStarted,
          properties: {'placement': widget.placement});
      // v1: 実機では AdMob のリワード広告表示。ここでは擬似的に視聴完了とみなす。
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await adsRepo.logAdEvent(
          placement: widget.placement, eventType: 'reward_completed');
      analytics.log(AppEvents.rewardAdCompleted,
          properties: {'placement': widget.placement});

      await ref.read(creditServiceProvider).grantReward();
      ref.invalidate(creditBalanceProvider);
      widget.onRewarded?.call();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppOutlinedButton(
      label: widget.label,
      icon: Icons.play_circle_outline,
      loading: _loading,
      onPressed: _watch,
    );
  }
}
