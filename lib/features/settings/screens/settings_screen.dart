import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/subscription_state.dart';
import '../../../data/models/user_profile.dart';
import '../../../domain/services/analytics_service.dart';
import '../../home/widgets/home_header.dart' show HomeHeader;
import '../../item_form/widgets/item_form_parts.dart';
import '../../legal/legal_content.dart';
import '../../release/providers/release_policy_providers.dart';
import '../../support/providers/support_providers.dart';
import '../widgets/settings_parts.dart';
import '../widgets/usage_summary_card.dart';

/// 設定画面のテスト用キー（Phase UI-7）。
class SettingsScreenKeys {
  static const faqTile = Key('settingsFaqTile');
  const SettingsScreenKeys._();

  static const profileCard = Key('settingsProfileCard');
  static const notificationEntry = Key('settingsNotificationEntry');
  static const aiDataUsageEntry = Key('settingsAiDataUsageEntry');
  static const upgradeEntry = Key('settingsUpgradeEntry');
  static const restoreEntry = Key('settingsRestoreEntry');
  static const manageSubscriptionEntry = Key('settingsManageSubscription');
  static const regionEntry = Key('settingsRegionEntry');
  static const weatherEntry = Key('settingsWeatherEntry');
  static const signOutButton = Key('settingsSignOut');
  static const deleteAccountEntry = Key('settingsDeleteAccount');
  static const debugSection = Key('settingsDebugSection');
  static const contactTile = Key('settingsContactTile');
  static const serviceStatusTile = Key('settingsServiceStatusTile');
  static const whatsNewTile = Key('settingsWhatsNewTile');
}

/// 設定トップ（Phase UI-7 §3）。
///
/// ホーム右上の歯車から開く補助画面。下部ナビは表示しない（root navigator）。
/// テーマ・配色・外観の変更項目は持たない（デザインは1種類に固定）。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  /// 未読件数を最後に取り直した時刻（Phase OPS-3.1 §9）。
  DateTime? _unreadFetchedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unreadFetchedAt = DateTime.now();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Foreground 復帰時、前回取得から60秒以上経っていれば未読を更新する。
    if (state != AppLifecycleState.resumed) return;
    if (!shouldRefreshSupportUnread(_unreadFetchedAt)) return;
    _unreadFetchedAt = DateTime.now();
    ref.invalidate(supportUnreadSummaryProvider);
  }

  bool _deletingAccount = false; // 退会処理中（二重押し防止）
  bool _restoring = false; // 購入復元中（二重押し防止・PROD-2）
  bool _grantingReward = false; // リワード付与テスト中（二重押し防止）
  bool _signingOut = false; // ログアウト中（二重押し防止）

  String _regionLabel(UserProfile? u) {
    final pref = u?.prefecture;
    final city = u?.city;
    if (pref == null || pref.isEmpty) return '未設定';
    return [pref, if (city != null && city.isNotEmpty) city].join(' ');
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
        content: const Text('これはログアウトではなく「退会」です。\n'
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
                  style: TextStyle(color: ClosettaDangerButton.danger))),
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
      // 失敗しても安全に元の状態へ戻し、再試行できるようにする（§27）。
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
          content: Text('アカウントを削除できませんでした\n通信状態を確認して、もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  /// 開発用：リワード付与テスト（Phase 5.28）。kDebugMode && !Env.useMock のみ表示。
  Future<void> _onGrantRewardTest() async {
    if (_grantingReward) return;
    final billing = ref.read(billingRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _grantingReward = true);
    try {
      await billing.grantRewardCredit();
      container.invalidate(creditBalanceProvider);
      container.invalidate(usageSummaryProvider);
      if (!mounted) return;
      messenger
          .showSnackBar(const SnackBar(content: Text('AIクレジットを1回分付与しました')));
    } on LimitReachedError {
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('本日の上限に達しました')));
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('リワード付与に失敗しました')));
    } finally {
      if (mounted) setState(() => _grantingReward = false);
    }
  }

  /// ログアウト本体。処理順序（Push解除→広告破棄→RevenueCat→signOut→refresh）は維持する。
  Future<void> _signOut() async {
    if (_signingOut) return;
    // await 後は Router が AuthScreen へ遷移し、この画面は dispose される。
    // 必要な repository / notifier は await 前に退避し、以後 ref は使わない。
    final auth = ref.read(authRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final rc = ref.read(revenueCatServiceProvider);
    final ads = ref.read(adsServiceProvider);
    final push = ref.read(pushControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _signingOut = true);
    try {
      // Push：この端末の Token 解除・リスナー破棄・保留 Deep Link 破棄（PROD-4）。
      // unregister は Verify JWT ON のため signOut より先に行う。
      await push.onLogout();
      // logout 時は全広告を破棄（新ユーザーの plan 確定まで表示しない・PROD-3）。
      await ads.disposeAllAds();
      // RevenueCat のユーザー関連付けを解除（次ログインで新 user.id に紐付け）。
      await rc.logOut();
      await auth.signOut();
      // 退避済み notifier で認証状態を再判定（ref は触らない）。
      await authController.refresh();
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('ログアウトできませんでした。もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  /// 購入の復元（RevenueCat・PROD-2）。ユーザー操作時のみ実行する。
  Future<void> _restorePurchases() async {
    if (_restoring) return;
    final svc = ref.read(revenueCatServiceProvider);
    final sync = ref.read(subscriptionSyncRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final ads = ref.read(adsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    if (!svc.isAvailable) {
      messenger.showSnackBar(const SnackBar(content: Text('現在、購入手続きを開始できません')));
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
          await ads.disposeAllAds();
          container.invalidate(currentProfileProvider);
          container.invalidate(usageSummaryProvider);
          if (!mounted) return;
          messenger.showSnackBar(const SnackBar(content: Text('購入を復元しました')));
          break;
        case PurchaseOutcome.noEntitlement:
          analytics.log(AppEvents.restoreNoPurchase);
          if (!mounted) return;
          messenger.showSnackBar(
              const SnackBar(content: Text('復元できる購入が見つかりませんでした')));
          break;
        default:
          analytics.log(AppEvents.restoreFailed);
          if (!mounted) return;
          messenger.showSnackBar(
              const SnackBar(content: Text('復元できませんでした。もう一度お試しください')));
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
        messenger.showSnackBar(
            const SnackBar(content: Text('サブスクリプション管理はストアの設定から行えます')));
      }
      return;
    }
    analytics.log(AppEvents.subscriptionManagementOpened);
    final uri = Uri.tryParse(state.managementUrl!);
    if (uri != null) {
      // WebView は使わず OS の外部ブラウザ/ストアで開く（URLはログ・画面へ出さない）。
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _openLegal(LegalDoc doc) => context.push(RouteNames.legal, extra: doc);

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentProfileProvider);
    final user = userAsync.valueOrNull;
    final isPremium = user?.isPremium == true;
    final gap = DesignTokens.brand.sectionGap;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: '設定',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  8,
                  DesignTokens.brand.screenPadding,
                  32,
                ),
                children: [
                  SettingsProfileCard(
                    key: SettingsScreenKeys.profileCard,
                    loading: userAsync.isLoading,
                    displayName: HomeHeader.displayNameOf(user?.displayName),
                    email: user?.email,
                    avatarUrl: user?.avatarUrl,
                    isPremium: isPremium,
                    onTap: () => context.push(RouteNames.profileSettings),
                  ),
                  SizedBox(height: gap),

                  // プラン・利用状況（Paywall 本体の刷新は UI-8）
                  SettingsSection(
                    title: 'プラン・利用状況',
                    children: [
                      _PlanRow(isPremium: isPremium),
                      if (!isPremium)
                        SettingsTile(
                          key: SettingsScreenKeys.upgradeEntry,
                          icon: Icons.workspace_premium_outlined,
                          title: 'Premiumにアップグレード',
                          description: 'AIコーデ・登録枠を広げたいときに',
                          onTap: () => context.push(RouteNames.paywall),
                        ),
                      SettingsTile(
                        key: SettingsScreenKeys.restoreEntry,
                        icon: Icons.restore,
                        title: '購入を復元',
                        description: '機種変更・再インストール後はこちら',
                        loading: _restoring,
                        onTap: _restoring ? null : _restorePurchases,
                      ),
                      if (isPremium)
                        SettingsTile(
                          key: SettingsScreenKeys.manageSubscriptionEntry,
                          icon: Icons.manage_accounts_outlined,
                          title: 'サブスクリプションを管理',
                          description: 'ストアの設定画面を開きます',
                          onTap: _openManagementUrl,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const UsageSummaryCard(),
                  SizedBox(height: gap),

                  // アプリ設定（編集はプロフィール画面へ集約する）
                  SettingsSection(
                    title: 'アプリ設定',
                    children: [
                      SettingsTile(
                        key: SettingsScreenKeys.regionEntry,
                        icon: Icons.location_on_outlined,
                        title: '地域設定',
                        description: '天気の取得に使います',
                        trailingLabel: _regionLabel(user),
                        onTap: () => context.push(RouteNames.profileSettings),
                      ),
                      SettingsTile(
                        key: SettingsScreenKeys.weatherEntry,
                        icon: Icons.cloud_outlined,
                        title: '天気連動',
                        description: '天気に合わせたコーデ提案に使用します',
                        trailingLabel:
                            (user?.weatherEnabled ?? true) ? 'オン' : 'オフ',
                        onTap: () => context.push(RouteNames.profileSettings),
                      ),
                    ],
                  ),
                  SizedBox(height: gap),

                  // 通知（全スイッチは子画面へ・§9）
                  SettingsSection(
                    title: '通知',
                    children: [_notificationTile()],
                  ),
                  SizedBox(height: gap),

                  // プライバシー・法務
                  SettingsSection(
                    title: 'プライバシー・法務',
                    children: [
                      SettingsTile(
                        key: SettingsScreenKeys.aiDataUsageEntry,
                        icon: Icons.smart_toy_outlined,
                        title: 'AI機能とデータ利用について',
                        description: '画像や入力情報の取り扱い',
                        onTap: () => context.push(RouteNames.aiDataUsage),
                      ),
                      SettingsTile(
                        icon: Icons.description_outlined,
                        title: '利用規約',
                        onTap: () => _openLegal(LegalDoc.terms),
                      ),
                      SettingsTile(
                        icon: Icons.privacy_tip_outlined,
                        title: 'プライバシーポリシー',
                        onTap: () => _openLegal(LegalDoc.privacy),
                      ),
                      SettingsTile(
                        icon: Icons.receipt_long_outlined,
                        title: '特定商取引法に基づく表記',
                        onTap: () => _openLegal(LegalDoc.tokushoho),
                      ),
                      // 広告プライバシー設定（UMP が要求する地域のみ表示・PROD-3）
                      ...ref.watch(adPrivacyOptionsRequiredProvider).maybeWhen(
                            data: (required) => required
                                ? [
                                    SettingsTile(
                                      icon: Icons.ads_click_outlined,
                                      title: '広告プライバシー設定',
                                      onTap: () => ref
                                          .read(adsServiceProvider)
                                          .showPrivacyOptionsForm(),
                                    ),
                                  ]
                                : const <Widget>[],
                            orElse: () => const <Widget>[],
                          ),
                    ],
                  ),
                  SizedBox(height: gap),

                  // サポート・アプリ情報
                  SettingsSection(
                    title: 'サポート・アプリ情報',
                    children: [
                      SettingsTile(
                        key: SettingsScreenKeys.faqTile,
                        icon: Icons.help_outline,
                        title: 'よくある質問',
                        description: '使い方・トラブル・課金について',
                        onTap: () => context.push(RouteNames.faq),
                      ),
                      // サービス状況（Phase OPS-4 §12.1）。
                      // 並びは「よくある質問 → サービス状況 → お問い合わせ」。
                      SettingsTile(
                        key: SettingsScreenKeys.serviceStatusTile,
                        icon: Icons.monitor_heart_outlined,
                        title: 'サービス状況',
                        description: '障害・メンテナンスのお知らせ',
                        onTap: () => context.push(RouteNames.serviceStatus),
                      ),
                      SettingsTile(
                        key: SettingsScreenKeys.contactTile,
                        icon: Icons.mail_outline,
                        title: 'お問い合わせ',
                        description: 'FAQで解決しない場合はこちら',
                        // 取得失敗・0件のときは Badge を出さない
                        // （0 と断定しない）。
                        badgeLabel:
                            ref.watch(supportUnreadSummaryProvider).maybeWhen(
                                  data: (summary) =>
                                      summary != null && summary.totalUnread > 0
                                          ? summary.badgeLabel
                                          : null,
                                  orElse: () => null,
                                ),
                        onTap: () => context.push(RouteNames.contact),
                      ),
                      // 新機能・更新履歴（Phase OPS-7 §14）。
                      // 公開 Release Notes だけを表示する。
                      SettingsTile(
                        key: SettingsScreenKeys.whatsNewTile,
                        icon: Icons.auto_awesome_outlined,
                        title: '新機能・更新履歴',
                        onTap: () => context.push(RouteNames.whatsNew),
                      ),
                      // インストール済みアプリのバージョン（Phase OPS-7）。
                      // 取得できないときは定数へフォールバックするが、
                      // **更新判定にはこの表示値を使わない**。
                      SettingsTile(
                        icon: Icons.info_outline,
                        title: 'バージョン',
                        trailingLabel:
                            ref.watch(installedAppInfoProvider).maybeWhen(
                                      data: (info) => info.versionName.isEmpty
                                          ? null
                                          : 'v${info.versionName}'
                                              '${info.buildNumber != null ? ' (${info.buildNumber})' : ''}',
                                      orElse: () => null,
                                    ) ??
                                'v${AppConstants.appVersion}',
                      ),
                    ],
                  ),

                  // 開発用（本番ビルドでは表示しない）。
                  ..._debugSection(userAsync, gap),

                  SizedBox(height: gap),
                  // アカウント（ログアウトは危険色にしない・§26）
                  SettingsSection(
                    title: 'アカウント',
                    children: [
                      SettingsTile(
                        key: SettingsScreenKeys.signOutButton,
                        icon: Icons.logout,
                        title: _signingOut ? 'ログアウトしています…' : 'ログアウト',
                        loading: _signingOut,
                        onTap: _signingOut ? null : _signOut,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SettingsDangerTile(
                    key: SettingsScreenKeys.deleteAccountEntry,
                    title: 'アカウントを削除',
                    description: '登録したアイテム・画像・記録などが削除され、元に戻せません',
                    loading: _deletingAccount,
                    onTap: _deletingAccount ? null : _onDeleteAccount,
                  ),
                  if (Env.useMock) ...[
                    const SizedBox(height: 16),
                    const Center(
                      child: Text('モックモードで起動中',
                          style: TextStyle(
                              color: ClosettaBrand.textSecondary,
                              fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 通知への導線（1行のみ）。Master 状態を右側ラベルで示す。
  Widget _notificationTile() {
    final async = ref.watch(notificationSettingsProvider);
    return SettingsTile(
      key: SettingsScreenKeys.notificationEntry,
      icon: Icons.notifications_outlined,
      title: '通知設定',
      description: 'コーデ・着用記録・お知らせ',
      // 読み込み失敗時はラベルを出さない（推測しない）。
      trailingLabel: async.maybeWhen(
        data: (s) => s.masterEnabled ? 'オン' : 'オフ',
        orElse: () => null,
      ),
      loading: async.isLoading,
      onTap: () => context.push(RouteNames.notificationSettings),
    );
  }

  /// 開発用項目（kDebugMode のみ）。本番の表示条件は緩めない（§8.1）。
  List<Widget> _debugSection(AsyncValue<UserProfile?> userAsync, double gap) {
    final tiles = <Widget>[];
    // Premium 切替スタブは debug かつ mock モードのみ（Phase 5.28）。
    // 本番の plan 更新はストア課金 Webhook 側のみ（クライアント変更はDBが拒否）。
    if (kDebugMode && Env.useMock) {
      final u = userAsync.valueOrNull;
      tiles.add(SettingsSwitchTile(
        icon: Icons.science_outlined,
        title: 'Premium（開発用スタブ）',
        description: '課金連携前の動作確認用',
        value: u?.isPremium ?? false,
        onChanged: (v) async {
          final repo = ref.read(userRepositoryProvider);
          await repo.updatePlanMock(v ? 'premium' : 'free');
          if (!mounted) return;
          ref.invalidate(currentProfileProvider);
        },
      ));
    }
    // 実 Supabase 上での grant-reward-credit 動作確認用。mock では出さない。
    if (kDebugMode && !Env.useMock) {
      tiles.add(SettingsTile(
        icon: Icons.card_giftcard_outlined,
        title: '開発用：リワード付与テスト',
        description: 'AIクレジットを1回分付与（Edge Function）',
        loading: _grantingReward,
        onTap: _grantingReward ? null : _onGrantRewardTest,
      ));
    }
    if (tiles.isEmpty) return const [];
    return [
      SizedBox(height: gap),
      SettingsSection(
        key: SettingsScreenKeys.debugSection,
        title: '開発用（デバッグビルドのみ）',
        children: tiles,
      ),
    ];
  }
}

/// プラン状態の1行（アップグレードCTAはこの下のタイルで出し分ける）。
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.isPremium});

  final bool isPremium;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: isPremium ? Icons.workspace_premium : Icons.person_outline,
      title: isPremium ? 'Premiumプラン' : '無料プラン',
      description: isPremium ? 'すべてのPremium機能を利用できます' : '下の使用状況で登録枠を確認できます',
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
            onPressed: _matched ? () => Navigator.of(context).pop(true) : null,
            child: const Text('アカウントを削除',
                style: TextStyle(color: ClosettaDangerButton.danger))),
      ],
    );
  }
}
