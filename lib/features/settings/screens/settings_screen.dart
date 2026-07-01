import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme_color.dart';
import '../../../data/models/user_profile.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';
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

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentProfileProvider);
    final themeColor = ref.watch(themeColorProvider);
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

          // 課金スタブ
          AppCard(
            child: Column(
              children: [
                _tile(Icons.workspace_premium_outlined, 'Premiumにアップグレード',
                    onTap: () => context.push(RouteNames.paywall)),
                // Premium 切替スタブは debug ビルドのみ表示（本番では非表示）
                if (kDebugMode)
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
