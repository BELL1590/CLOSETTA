import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/env.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/subscription_state.dart';
import '../../../data/models/user_profile.dart';
import '../../../domain/services/analytics_service.dart';
import '../../admin/providers/admin_providers.dart';
import '../../legal/legal_content.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';
import '../widgets/notification_settings_section.dart';
import '../widgets/region_edit_sheet.dart';
import '../widgets/usage_summary_card.dart';

/// SettingsScreen
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _deletingAccount = false; // 退会処理中（二重押し防止）
  bool _restoring = false; // 購入復元中（二重押し防止・PROD-2）
  bool _grantingReward = false; // リワード付与テスト中（二重押し防止）

  String _regionLabel(UserProfile? u) {
    final pref = u?.prefecture;
    final city = u?.city;
    if (pref == null || pref.isEmpty) return '未設定';
    return [pref, if (city != null && city.isNotEmpty) city].join(' ');
  }

  Future<void> _onEditRegion(UserProfile? u) async {
    final result = await showRegionEditSheet(
      context,
      prefecture: u?.prefecture,
      city: u?.city,
    );
    if (result == null || !mounted) return;
    final repo = ref.read(userRepositoryProvider);
    try {
      await repo.updateRegion(
        prefecture: result.prefecture,
        city: result.city,
      );
      // await 後に UI/ref を触る前に必ず mounted を確認する。
      if (!mounted) return;
      // 現在のユーザー情報を再取得 → Settings表示・天気などへ反映
      ref.invalidate(currentProfileProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('地域を更新しました')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('地域の更新に失敗しました。通信状態を確認してもう一度お試しください。')),
      );
    }
  }

  /// 退会・アカウント削除（Phase 5.28）。2段階確認 → Edge Function → signOut。
  Future<void> _onDeleteAccount() async {
    if (_deletingAccount) return;
    // await 前に依存を退避（削除後は Router 遷移で dispose されうる）
    final userRepo = ref.read(userRepositoryProvider);
    final auth = ref.read(authRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    // 1段階目：説明と確認
    final step1 = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('アカウントを削除しますか？'),
        content: const Text(
            'これはログアウトではなく「退会」です。\n'
            'アカウント（メール認証情報）・プロフィール・登録した服・画像・'
            '購入予定メモ・利用履歴・通知トークンはすべて削除されます。\n'
            'この操作は取り消せません。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('続ける',
                  style: TextStyle(color: AppColors.warning))),
        ],
      ),
    );
    if (step1 != true || !mounted) return;

    // 2段階目：「削除」の入力を要求
    final step2 = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteConfirmDialog(),
    );
    if (step2 != true || !mounted) return;

    // await 前に退避（削除後は Router 遷移で dispose されうる）
    final push = ref.read(pushControllerProvider);
    setState(() => _deletingAccount = true);
    try {
      // Push の端末側後始末（JWT が有効なうちに Token 解除・PROD-4）。
      // サーバー側の全Token・設定・jobs は users への FK cascade で消える。
      await push.onLogout();
      // Edge Function が JWT 本人の Storage/DB/auth user を削除する
      await userRepo.requestAccountDeletion();
      // ローカルセッションを破棄 → Router がログイン画面へ（以後 ref は触らない）
      await auth.signOut();
      await authController.refresh();
    } catch (_) {
      // 失敗しても安全に元の状態へ戻し、再試行できるようにする（§11）。
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'アカウント削除に失敗しました。通信状態を確認して、もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  /// 開発用：リワード付与テスト（Phase 5.28）。kDebugMode && !Env.useMock のみ表示。
  /// grant-reward-credit Edge Function を呼び、成功時に残高・使用状況を再取得する。
  Future<void> _onGrantRewardTest() async {
    if (_grantingReward) return;
    // await 前に依存を退避（await 後に dispose 済み ref は触らない）。
    final billing = ref.read(billingRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _grantingReward = true);
    try {
      await billing.grantRewardCredit();
      // 退避済み container で残高・使用状況を再取得（root container・dispose 後も安全）。
      container.invalidate(creditBalanceProvider);
      container.invalidate(usageSummaryProvider);
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('AIクレジットを1回分付与しました')));
    } on LimitReachedError {
      if (!mounted) return;
      messenger
          .showSnackBar(const SnackBar(content: Text('本日の上限に達しました')));
    } catch (_) {
      if (!mounted) return;
      messenger
          .showSnackBar(const SnackBar(content: Text('リワード付与に失敗しました')));
    } finally {
      if (mounted) setState(() => _grantingReward = false);
    }
  }

  /// ログアウト本体（standard / Rose 共有）。処理内容は従来と同一。
  Future<void> _signOut() async {
    // await 後は Router が AuthScreen へ遷移し、この画面は dispose される。
    // 必要な repository / notifier は await 前に退避し、以後 ref は使わない。
    final auth = ref.read(authRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final rc = ref.read(revenueCatServiceProvider);
    final ads = ref.read(adsServiceProvider);
    final push = ref.read(pushControllerProvider);
    // Push：この端末の Token 解除・リスナー破棄・保留 Deep Link 破棄（PROD-4）。
    // unregister は Verify JWT ON のため signOut より先に行う。
    await push.onLogout();
    // logout 時は全広告を破棄（新ユーザーの plan 確定まで表示しない・PROD-3）。
    await ads.disposeAllAds();
    // RevenueCat のユーザー関連付けを解除（次ログインで新 user.id に紐付け）。
    // mock/未対応/キー未設定なら内部で no-op。
    await rc.logOut();
    await auth.signOut();
    // 退避済み notifier で認証状態を再判定（ref は触らない）。
    await authController.refresh();
  }

  /// 購入の復元（RevenueCat・PROD-2）。ユーザー操作時のみ実行する。
  Future<void> _restorePurchases() async {
    if (_restoring) return;
    final svc = ref.read(revenueCatServiceProvider);
    final sync = ref.read(subscriptionSyncRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    if (!svc.isAvailable) {
      messenger.showSnackBar(
          const SnackBar(content: Text('現在、購入手続きを開始できません')));
      return;
    }
    analytics.log(AppEvents.restoreStarted);
    setState(() => _restoring = true);
    try {
      final result = await svc.restore();
      switch (result.outcome) {
        case PurchaseOutcome.success:
          analytics.log(AppEvents.restoreSucceeded);
          await sync.sync();
          // Premium 復元：ロード済み広告を即 dispose（PROD-3 §14）
          await ref.read(adsServiceProvider).disposeAllAds();
          container.invalidate(currentProfileProvider);
          container.invalidate(usageSummaryProvider);
          if (!mounted) return;
          messenger.showSnackBar(
              const SnackBar(content: Text('購入を復元しました')));
          break;
        case PurchaseOutcome.noEntitlement:
          analytics.log(AppEvents.restoreNoPurchase);
          if (!mounted) return;
          messenger.showSnackBar(const SnackBar(
              content: Text('復元できる購入が見つかりませんでした')));
          break;
        default:
          analytics.log(AppEvents.restoreFailed);
          if (!mounted) return;
          messenger.showSnackBar(const SnackBar(
              content: Text('復元できませんでした。もう一度お試しください')));
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  /// サブスクリプション管理URLを OS のブラウザで開く（managementUrl がある時のみ）。
  Future<void> _openManagementUrl() async {
    final svc = ref.read(revenueCatServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final state = await svc.currentState();
    if (!state.hasManagementUrl) {
      if (mounted) {
        messenger.showSnackBar(const SnackBar(
            content: Text('サブスクリプション管理はストアの設定から行えます')));
      }
      return;
    }
    analytics.log(AppEvents.subscriptionManagementOpened);
    final uri = Uri.tryParse(state.managementUrl!);
    if (uri != null) {
      // WebView は使わず OS の外部ブラウザ/ストアで開く。
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentProfileProvider);
    final colors = ref.watch(colorTokensProvider);
    final tokens = ref.watch(designTokensProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: EdgeInsets.all(tokens.screenPadding),
        children: [
          userAsync.maybeWhen(
            data: (u) => AppCard(
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppColors.accent,
                    child: Icon(Icons.person, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(u?.displayName ?? u?.email ?? 'ユーザー',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(u?.isPremium == true ? 'Premiumプラン' : '無料プラン',
                            style: const TextStyle(
                                color: AppColors.textSub, fontSize: 12)),
                      ],
                    ),
                  ),
                  // プラン状態の表示のみ（アップグレード導線は下のカードに集約）
                  if (u?.isPremium == true) const PremiumBadge(),
                ],
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          const SizedBox(height: 16),

          // 使用状況（Phase 5.17）
          const UsageSummaryCard(),
          const SizedBox(height: 16),

          // 課金スタブ
          AppCard(
            child: Column(
              children: [
                _tile(Icons.workspace_premium_outlined, 'Premiumにアップグレード',
                    onTap: () => context.push(RouteNames.paywall)),
                const Divider(height: 1),
                // 購入の復元（ストア要件・PROD-2 の処理を共有）。
                _tile(Icons.restore, '購入を復元',
                    subtitle: _restoring ? '復元しています...' : null,
                    onTap: _restoring ? null : _restorePurchases),
                // Premium 利用中のみ管理導線（managementUrl がある時のみ開く）。
                ...userAsync.maybeWhen(
                  data: (u) => u?.isPremium == true
                      ? [
                          const Divider(height: 1),
                          _tile(Icons.manage_accounts_outlined,
                              'サブスクリプションを管理',
                              onTap: _openManagementUrl),
                        ]
                      : const <Widget>[],
                  orElse: () => const <Widget>[],
                ),
                // Premium 切替スタブは debug かつ mock モードのみ（Phase 5.28）。
                // 本番の plan 更新はストア課金 Webhook 側のみ（クライアント変更はDBが拒否）。
                if (kDebugMode && Env.useMock)
                  userAsync.maybeWhen(
                    data: (u) => Column(
                      children: [
                        const Divider(height: 1),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: AppColors.primary,
                          secondary: const Icon(Icons.science_outlined,
                              color: AppColors.primaryDark),
                          title: const Text('Premium（開発用スタブ）'),
                          subtitle: const Text('課金連携前の動作確認用'),
                          value: u?.isPremium ?? false,
                          onChanged: (v) async {
                            final repo = ref.read(userRepositoryProvider);
                            await repo.updatePlanMock(v ? 'premium' : 'free');
                            if (!mounted) return;
                            ref.invalidate(currentProfileProvider);
                          },
                        ),
                      ],
                    ),
                    orElse: () => const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 開発用：リワード付与テスト（Phase 5.28）。
          // 実 Supabase 上での grant-reward-credit 動作確認用。mock では出さない。
          if (kDebugMode && !Env.useMock) ...[
            AppCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.card_giftcard_outlined,
                    color: AppColors.primaryDark),
                title: const Text('開発用：リワード付与テスト'),
                subtitle: const Text('AIクレジットを1回分付与（Edge Function）'),
                trailing: _grantingReward
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: _grantingReward ? null : _onGrantRewardTest,
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 環境設定
          AppCard(
            child: Column(
              children: [
                userAsync.maybeWhen(
                  data: (u) => _tile(
                    Icons.location_on_outlined,
                    '地域設定',
                    subtitle: _regionLabel(u),
                    onTap: () => _onEditRegion(u),
                  ),
                  orElse: () => _tile(Icons.location_on_outlined, '地域設定'),
                ),
                const Divider(height: 1),
                userAsync.maybeWhen(
                  data: (u) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: AppColors.primary,
                    secondary: const Icon(Icons.cloud_outlined,
                        color: AppColors.primaryDark),
                    title: const Text('天気連動'),
                    subtitle: const Text('天気に合わせたコーデ提案'),
                    value: u?.weatherEnabled ?? true,
                    onChanged: (v) async {
                      final repo = ref.read(userRepositoryProvider);
                      await repo.updateUserProfile({'weather_enabled': v});
                      if (!mounted) return;
                      ref.invalidate(currentProfileProvider);
                    },
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 通知設定（Phase PROD-4・本番設定）
          const AppCard(
            child: NotificationSettingsSection(
              activeColor: AppColors.primary,
              iconColor: AppColors.primaryDark,
              subtleColor: AppColors.textSub,
            ),
          ),
          const SizedBox(height: 16),

          // 情報
          AppCard(
            child: Column(
              children: [
                _tile(Icons.description_outlined, '利用規約',
                    onTap: () =>
                        context.push(RouteNames.legal, extra: LegalDoc.terms)),
                const Divider(height: 1),
                _tile(Icons.privacy_tip_outlined, 'プライバシーポリシー',
                    subtitle: '正確な住所は保存しません',
                    onTap: () => context.push(RouteNames.legal,
                        extra: LegalDoc.privacy)),
                const Divider(height: 1),
                _tile(Icons.receipt_long_outlined, '特定商取引法に基づく表記',
                    onTap: () => context.push(RouteNames.legal,
                        extra: LegalDoc.tokushoho)),
                const Divider(height: 1),
                _tile(Icons.mail_outline, 'お問い合わせ',
                    onTap: () => context.push(RouteNames.contact)),
                // 広告プライバシー設定（UMP が要求する地域のみ表示・PROD-3）
                ...ref.watch(adPrivacyOptionsRequiredProvider).maybeWhen(
                      data: (required) => required
                          ? [
                              const Divider(height: 1),
                              _tile(Icons.ads_click_outlined,
                                  '広告プライバシー設定',
                                  onTap: () => ref
                                      .read(adsServiceProvider)
                                      .showPrivacyOptionsForm()),
                            ]
                          : const <Widget>[],
                      orElse: () => const <Widget>[],
                    ),
                const Divider(height: 1),
                _tile(Icons.info_outline, 'バージョン', trailing: 'v1.0.0'),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 管理者メニュー（Phase 5.29）。管理者のみ表示（一般ユーザーは完全非表示）。
          // 判定は DB の is_admin() RPC（クライアントから付与不可）。
          ...ref.watch(adminStatusProvider).maybeWhen(
                data: (isAdmin) => isAdmin
                    ? [
                        AppCard(
                          child: Column(
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                    Icons.admin_panel_settings_outlined,
                                    color: AppColors.primaryDark),
                                title: const Text('管理者メニュー'),
                                subtitle:
                                    const Text('管理ダッシュボード（閲覧のみ）'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () =>
                                    context.push(RouteNames.adminDashboard),
                              ),
                              const Divider(height: 1),
                              // Phase 5.31.3：Gemini 設定の状態確認・疎通テスト
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.smart_toy_outlined,
                                    color: AppColors.primaryDark),
                                title: const Text('AIプロバイダー状態'),
                                subtitle: const Text(
                                    'Gemini設定・モデル対応・疎通テスト'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () =>
                                    context.push(RouteNames.aiProviderAdmin),
                              ),
                              const Divider(height: 1),
                              // 本番FCM経路のテストPush（管理者本人の端末へ）
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                    Icons.notifications_active_outlined,
                                    color: AppColors.primaryDark),
                                title: const Text('通知配信'),
                                subtitle: const Text(
                                    '本人テスト / 全ユーザー一斉配信'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () =>
                                    context.push(RouteNames.adminTestPush),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ]
                    : const <Widget>[],
                orElse: () => const <Widget>[],
              ),

          OutlinedButton.icon(
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
            label: const Text('ログアウト'),
          ),
          const SizedBox(height: 12),

          // 退会（Phase 5.28）。2段階確認・削除中は無効化。
          TextButton.icon(
            onPressed: _deletingAccount ? null : _onDeleteAccount,
            style: TextButton.styleFrom(foregroundColor: AppColors.warning),
            icon: _deletingAccount
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_forever_outlined),
            label: Text(_deletingAccount ? '削除中...' : 'アカウントを削除'),
          ),
          if (Env.useMock) ...[
            const SizedBox(height: 12),
            const Center(
              child: Text('モックモードで起動中',
                  style: TextStyle(color: AppColors.textSub, fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7B）----

  Widget _tile(IconData icon, String title,
      {String? subtitle, String? trailing, VoidCallback? onTap}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: AppColors.primaryDark),
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle) : null,
      trailing: trailing != null
          ? Text(trailing, style: const TextStyle(color: AppColors.textSub))
          : (onTap != null ? const Icon(Icons.chevron_right) : null),
      onTap: onTap,
    );
  }
}

/// 退会2段階目：「削除」と入力して確定する Dialog（Phase 5.28）。
/// controller のライフサイクルを自身で管理する（閉じアニメーション中の dispose 事故防止）。
class _DeleteConfirmDialog extends StatefulWidget {
  const _DeleteConfirmDialog();

  @override
  State<_DeleteConfirmDialog> createState() => _DeleteConfirmDialogState();
}

class _DeleteConfirmDialogState extends State<_DeleteConfirmDialog> {
  // 必ず空文字で初期化する（placeholder と入力値を混同させない）。
  final _controller = TextEditingController();

  bool get _matched => _controller.text.trim() == '削除';

  @override
  void initState() {
    super.initState();
    // 入力変化で削除ボタンの有効/無効を更新する。
    _controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('本当に削除しますか？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('確認のため、下の入力欄に「削除」と入力してください'),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: false,
            decoration: const InputDecoration(hintText: 'ここに入力'),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル')),
        TextButton(
            // 入力が完全に「削除」と一致するまで押せない。
            onPressed:
                _matched ? () => Navigator.of(context).pop(true) : null,
            child: const Text('アカウントを削除',
                style: TextStyle(color: AppColors.warning))),
      ],
    );
  }
}
