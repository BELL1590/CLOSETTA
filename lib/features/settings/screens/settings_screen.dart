import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/app_theme_color.dart';
import '../../../data/models/user_profile.dart';
import '../../admin/providers/admin_providers.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';
import '../widgets/design_skin_sheet.dart';
import '../widgets/region_edit_sheet.dart';
import '../widgets/theme_color_sheet.dart';
import '../widgets/usage_summary_card.dart';

/// SettingsScreen
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _notificationsOn = false; // 通知はUIのみ（FCMは後フェーズ）
  bool _deletingAccount = false; // 退会処理中（二重押し防止）
  bool _grantingReward = false; // リワード付与テスト中（二重押し防止）

  void _placeholder(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label は準備中です')),
    );
  }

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

  Future<void> _onEditThemeColor(AppThemeColor current) async {
    final selected = await showThemeColorSheet(context, current: current);
    if (selected == null || selected == current || !mounted) return;
    // await 前に必要な repository / notifier / cache を退避する。
    final repo = ref.read(userRepositoryProvider);
    final cacheNotifier = ref.read(cachedThemeColorProvider.notifier);
    final cache = ref.read(themeColorCacheProvider);
    try {
      await repo.updateThemeColor(selected);
      // 退避済みの notifier / cache を使う（await 後に ref は触らない）。
      // これらは root container 上のオブジェクトで、画面 dispose 後も安全。
      cacheNotifier.state = selected;
      cache.saveLastThemeColor(selected); // fire-and-forget（内部 try/catch 済み）
      if (!mounted) return;
      ref.invalidate(currentProfileProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('テーマカラーを変更しました')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('テーマカラーの変更に失敗しました。もう一度お試しください。')),
      );
    }
  }

  Future<void> _onEditDesignSkin(AppDesignTheme current) async {
    final selected = await showDesignSkinSheet(context, current: current);
    if (selected == null || selected == current || !mounted) return;
    // await 前に repository / notifier / cache を退避（await 後に ref は触らない）。
    final repo = ref.read(userRepositoryProvider);
    final cacheNotifier = ref.read(cachedDesignThemeProvider.notifier);
    final cache = ref.read(designThemeCacheProvider);
    try {
      await repo.updateDesignTheme(selected);
      // 認証前画面用の前回スキンキャッシュも同期（fire-and-forget・UI-7A）。
      cacheNotifier.state = selected;
      cache.saveLastDesignTheme(selected);
      if (!mounted) return;
      ref.invalidate(currentProfileProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('デザインを変更しました')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('デザインの変更に失敗しました。もう一度お試しください。')),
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
            '登録した服、購入予定メモ、画像、利用履歴はすべて削除されます。\n'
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

    setState(() => _deletingAccount = true);
    try {
      // Edge Function が JWT 本人の Storage/DB/auth user を削除する
      await userRepo.requestAccountDeletion();
      // ローカルセッションを破棄 → Router がログイン画面へ（以後 ref は触らない）
      await auth.signOut();
      await authController.refresh();
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('アカウント削除に失敗しました')));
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

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentProfileProvider);
    final themeColor = ref.watch(themeColorProvider);
    final designSkin = ref.watch(designThemeProvider);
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

          // テーマカラー（Phase 5.24.1）
          AppCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.border),
                ),
              ),
              title: const Text('テーマカラー'),
              subtitle: Text('現在：${themeColor.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _onEditThemeColor(themeColor),
            ),
          ),
          const SizedBox(height: 16),

          // デザイン（Phase 5.29：スタンダード / 洋裁室 / クローゼット手帳）
          AppCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading:
                  const Icon(Icons.palette_outlined, color: AppColors.primaryDark),
              title: const Text('デザイン'),
              subtitle: Text('現在：${designSkin.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _onEditDesignSkin(designSkin),
            ),
          ),
          const SizedBox(height: 16),

          // 課金スタブ
          AppCard(
            child: Column(
              children: [
                _tile(Icons.workspace_premium_outlined, 'Premiumにアップグレード',
                    onTap: () => context.push(RouteNames.paywall)),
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
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: AppColors.primary,
                  secondary: const Icon(Icons.notifications_outlined,
                      color: AppColors.primaryDark),
                  title: const Text('通知'),
                  subtitle: const Text('天気・着用リマインド（準備中）'),
                  value: _notificationsOn,
                  onChanged: (v) => setState(() => _notificationsOn = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 情報
          AppCard(
            child: Column(
              children: [
                _tile(Icons.description_outlined, '利用規約',
                    onTap: () => _placeholder('利用規約')),
                const Divider(height: 1),
                _tile(Icons.privacy_tip_outlined, 'プライバシーポリシー',
                    subtitle: '正確な住所は保存しません',
                    onTap: () => _placeholder('プライバシーポリシー')),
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
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ]
                    : const <Widget>[],
                orElse: () => const <Widget>[],
              ),

          OutlinedButton.icon(
            onPressed: () async {
              // await 後は Router が AuthScreen へ遷移し、この画面は dispose される。
              // 必要な repository / notifier は await 前に退避し、以後 ref は使わない。
              final auth = ref.read(authRepositoryProvider);
              final authController = ref.read(authControllerProvider.notifier);
              await auth.signOut();
              // 退避済み notifier で認証状態を再判定（ref は触らない）。
              await authController.refresh();
            },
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
