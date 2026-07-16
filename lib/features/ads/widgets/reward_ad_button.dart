import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../domain/services/ads/ads_service.dart';
import '../../../shared/widgets/app_button.dart';

/// リワード広告ボタン（PROD-3 で AdMob 本番接続）
///
/// - mock（Supabase 未設定・テスト）: 既存のモックダイアログ → ローカル付与
/// - 本番: create-ad-reward-session → AdMob Rewarded（SSV custom_data =
///   session ID）→ 視聴完了はクライアントでは付与せず、サーバー（SSV）確定を
///   待って残高を再取得する（二重付与なし・自己申告不可）。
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

    // 本番（Supabase 設定済み）は AdMob Rewarded + SSV。
    if (!Env.useMock) {
      await _watchReal(reward);
      return;
    }

    // モック広告ダイアログ（開発・テスト用）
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

  /// 本番: SSV セッション作成 → Rewarded 表示 → サーバー確定を待つ。
  /// onUserEarnedReward（クライアント）だけでは付与しない（PROD-3 §17）。
  Future<void> _watchReal(dynamic reward) async {
    if (_loading) return;
    final ads = ref.read(adsServiceProvider);
    final sessions = ref.read(adRewardRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _loading = true);
    try {
      final sessionId = await sessions.createRewardSession();
      if (sessionId == null || !ads.isAvailable) {
        reward.onAdFailed(widget.placement);
        messenger.showSnackBar(const SnackBar(
            content: Text('広告を読み込めませんでした。時間をおいてもう一度お試しください')));
        return;
      }
      final outcome = await ads.showRewarded(sessionId: sessionId);
      switch (outcome) {
        case RewardedAdOutcome.earned:
          // DB 付与はサーバー（SSV 署名検証後）。ここでは確認中の案内のみ。
          messenger.showSnackBar(
              const SnackBar(content: Text('広告の視聴を確認しています')));
          // SSV callback の到達を待って残高を再取得（ベストエフォート）
          await Future.delayed(const Duration(seconds: 3));
          container.invalidate(creditBalanceProvider);
          widget.onRewarded?.call();
        case RewardedAdOutcome.dismissed:
          // 途中で閉じた（reward なし）。エラー扱いしない。
          reward.onAdFailed(widget.placement);
        case RewardedAdOutcome.failed:
        case RewardedAdOutcome.unavailable:
          reward.onAdFailed(widget.placement);
          messenger.showSnackBar(const SnackBar(
              content:
                  Text('広告を読み込めませんでした。時間をおいてもう一度お試しください')));
      }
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
