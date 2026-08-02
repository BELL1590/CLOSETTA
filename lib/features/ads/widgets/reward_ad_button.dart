import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/credit_balance.dart';
import '../../../domain/services/ads/ads_service.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/closetta_components.dart';

/// リワード広告ボタン（PROD-3 で AdMob 本番接続 / 反映確認は Phase UI-8 §17）。
///
/// - mock（Supabase 未設定・テスト）: 開発用ダイアログ → ローカル付与
/// - 本番: create-ad-reward-session → AdMob Rewarded（SSV custom_data =
///   session ID）→ **クライアントでは付与せず**、サーバー（SSV）確定による
///   残高増加を確認してから「追加しました」と表示する。
///
/// `onRewarded` は残高（rewardCredits）の増加を確認できたときだけ呼ぶ。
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

  /// SSV 反映確認のポーリング回数（有限・無限待機しない）。
  static const int confirmAttempts = 4;

  /// ポーリング間隔。
  static const Duration confirmDelay = Duration(milliseconds: 900);

  static const buttonKey = Key('rewardAdButton');
  static const statusKey = Key('rewardAdStatus');
  static const retryConfirmKey = Key('rewardAdRetryConfirm');
  static const mockDialogKey = Key('rewardAdMockDialog');

  /// 残高が増えたか（rewardCredits の増加を優先し、total はフォールバック）。
  static bool increased(CreditBalance before, CreditBalance after) {
    if (after.rewardCredits > before.rewardCredits) return true;
    return after.total > before.total;
  }

  @override
  ConsumerState<RewardAdButton> createState() => _RewardAdButtonState();
}

/// 表示中の状態（文言分岐用）。
enum _RewardStage { idle, watching, confirming, confirmed, pending, failed }

class _RewardAdButtonState extends ConsumerState<RewardAdButton> {
  _RewardStage _stage = _RewardStage.idle;

  /// 「もう一度確認」で比較する基準残高（広告開始前の値）。
  CreditBalance? _baseline;

  bool get _busy =>
      _stage == _RewardStage.watching || _stage == _RewardStage.confirming;

  void _setStage(_RewardStage stage) {
    // dispose 後に setState しない。
    if (!mounted) return;
    setState(() => _stage = stage);
  }

  /// 有限回だけ残高を再取得して SSV 反映を確認する。
  Future<bool> _confirmReward(
    ProviderContainer container,
    CreditBalance before,
  ) async {
    for (var i = 0; i < RewardAdButton.confirmAttempts; i++) {
      await Future<void>.delayed(RewardAdButton.confirmDelay);
      container.invalidate(creditBalanceProvider);
      CreditBalance after;
      try {
        after = await container.read(creditBalanceProvider.future);
      } catch (_) {
        continue;
      }
      if (RewardAdButton.increased(before, after)) return true;
    }
    return false;
  }

  /// 確認結果に応じて状態・analytics・コールバックを確定する。
  Future<void> _applyConfirmation(
    ProviderContainer container,
    CreditBalance before,
  ) async {
    final analytics = ref.read(analyticsServiceProvider);
    _setStage(_RewardStage.confirming);
    final ok = await _confirmReward(container, before);
    if (!mounted) return;
    if (ok) {
      analytics.log(AppEvents.rewardConfirmationConfirmed,
          properties: {'placement': widget.placement});
      _setStage(_RewardStage.confirmed);
      // 反映を確認できたときだけ呼び出し側へ通知する。
      widget.onRewarded?.call();
      return;
    }
    // SSV の遅延を失敗と断定しない（同じ session で再付与も要求しない）。
    analytics.log(AppEvents.rewardConfirmationPending,
        properties: {'placement': widget.placement});
    _setStage(_RewardStage.pending);
  }

  Future<void> _watch() async {
    if (_busy) return;
    final reward = ref.read(rewardUnlockServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    // 広告開始前の残高を基準にする（§17）。
    CreditBalance before;
    try {
      before = await container.read(creditBalanceProvider.future);
    } catch (_) {
      before = const CreditBalance();
    }
    if (!mounted) return;
    _baseline = before;
    reward.onAdStarted(widget.placement);

    if (!Env.useMock) {
      await _watchReal(reward, container, before);
      return;
    }
    await _watchMock(reward, container, before);
  }

  /// 開発用のモック広告（Env.useMock のみ。release では通らない）。
  Future<void> _watchMock(
    dynamic reward,
    ProviderContainer container,
    CreditBalance before,
  ) async {
    _setStage(_RewardStage.watching);
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: RewardAdButton.mockDialogKey,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.modalRadius),
        ),
        title: const Text('広告（開発用）'),
        content: const Text('実際の広告の代わりです。\n「視聴完了」でAIクレジットを1回分追加します。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('閉じる'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('視聴完了'),
          ),
        ],
      ),
    );

    if (completed != true) {
      reward.onAdFailed(widget.placement);
      _setStage(_RewardStage.idle);
      return;
    }
    _setStage(_RewardStage.confirming);
    try {
      await reward.onAdCompleted(widget.placement);
    } catch (_) {
      _setStage(_RewardStage.failed);
      return;
    }
    // モックでも「残高が増えたこと」を確認してから成功表示にする。
    await _applyConfirmation(container, before);
  }

  /// 本番: SSV セッション作成 → Rewarded 表示 → サーバー確定を待つ。
  Future<void> _watchReal(
    dynamic reward,
    ProviderContainer container,
    CreditBalance before,
  ) async {
    final ads = ref.read(adsServiceProvider);
    final sessions = ref.read(adRewardRepositoryProvider);
    _setStage(_RewardStage.watching);
    try {
      // session ID は画面にもログにも出さない。
      final sessionId = await sessions.createRewardSession();
      if (sessionId == null || !ads.isAvailable) {
        reward.onAdFailed(widget.placement);
        _setStage(_RewardStage.failed);
        return;
      }
      final outcome = await ads.showRewarded(sessionId: sessionId);
      switch (outcome) {
        case RewardedAdOutcome.earned:
          // DB 付与はサーバー（SSV 署名検証後）。ここでは確認だけを行う。
          await _applyConfirmation(container, before);
        case RewardedAdOutcome.dismissed:
          // 途中で閉じた（reward なし）。エラー扱いしない。
          reward.onAdFailed(widget.placement);
          _setStage(_RewardStage.idle);
        case RewardedAdOutcome.failed:
        case RewardedAdOutcome.unavailable:
          reward.onAdFailed(widget.placement);
          _setStage(_RewardStage.failed);
      }
    } catch (_) {
      reward.onAdFailed(widget.placement);
      _setStage(_RewardStage.failed);
    }
  }

  /// 未反映のときの「もう一度確認」（同じ session で再付与は要求しない）。
  Future<void> _recheck() async {
    if (_busy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    await _applyConfirmation(container, _baseline ?? const CreditBalance());
  }

  ({String title, String? message, Color color})? _status() {
    switch (_stage) {
      case _RewardStage.idle:
      case _RewardStage.watching:
        return null;
      case _RewardStage.confirming:
        return (
          title: '広告の視聴を確認しています',
          message: null,
          color: ClosettaBrand.textSecondary
        );
      case _RewardStage.confirmed:
        return (
          title: 'AIクレジットを1回分追加しました',
          message: null,
          color: ClosettaBrand.primary
        );
      case _RewardStage.pending:
        return (
          title: '広告の視聴は完了しました',
          message: '報酬の反映を確認しています。少し時間をおいて残り回数をご確認ください。',
          color: ClosettaBrand.textSecondary
        );
      case _RewardStage.failed:
        return (
          title: '広告を読み込めませんでした',
          message: '時間をおいてもう一度お試しください。',
          color: ClosettaBrand.textSecondary
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClosettaSecondaryButton(
          key: RewardAdButton.buttonKey,
          label: widget.label,
          icon: Icons.play_circle_outline,
          loading: _busy,
          // 反映確認済みのあとは連続実行させない。
          onPressed:
              (_busy || _stage == _RewardStage.confirmed) ? null : _watch,
        ),
        if (status != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Column(
              key: RewardAdButton.statusKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.title,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                    color: status.color,
                  ),
                ),
                if (status.message != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    status.message!,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (_stage == _RewardStage.pending) ...[
          const SizedBox(height: 10),
          ClosettaSecondaryButton(
            key: RewardAdButton.retryConfirmKey,
            label: 'もう一度確認',
            onPressed: _busy ? null : _recheck,
          ),
        ],
      ],
    );
  }
}
