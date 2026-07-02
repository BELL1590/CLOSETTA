import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../shared/widgets/app_button.dart';

/// リワード広告ボタン（v1は視聴成功をモック・§19）
///
/// 押下 → reward_ad_started → モックダイアログ → 成功 →
/// reward_ad_completed + reward_credits付与 + ad_events/feature_usage_logs。
class RewardAdButton extends ConsumerStatefulWidget {
  final String placement;
  final String label;
  final VoidCallback? onRewarded;

  const RewardAdButton({
    super.key,
    required this.placement,
    this.label = '広告を見てもう1回使う',
    this.onRewarded,
  });

  @override
  ConsumerState<RewardAdButton> createState() => _RewardAdButtonState();
}

class _RewardAdButtonState extends ConsumerState<RewardAdButton> {
  bool _loading = false;

  Future<void> _watch() async {
    final reward = ref.read(rewardUnlockServiceProvider);
    reward.onAdStarted(widget.placement);

    // モック広告ダイアログ（本番は AdMob のリワード広告に差し替え）
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('広告（モック）'),
        content: const Text('実際の広告の代わりです。\n「視聴完了」で一時解放されます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('閉じる'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('視聴完了'),
          ),
        ],
      ),
    );

    if (completed != true) {
      reward.onAdFailed(widget.placement);
      return;
    }

    if (!mounted) return;
    // await 前に container を退避（dispose 後も安全・Phase 5.27）
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _loading = true);
    try {
      await reward.onAdCompleted(widget.placement);
      container.invalidate(creditBalanceProvider);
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
