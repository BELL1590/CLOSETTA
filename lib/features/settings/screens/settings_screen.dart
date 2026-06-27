import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/premium_badge.dart';

/// SettingsScreen
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentProfileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
                        Text(u?.displayName ?? u?.email ?? 'ゲスト',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(u?.isPremium == true ? 'Premiumプラン' : '無料プラン',
                            style: const TextStyle(
                                color: AppColors.textSub, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (u?.isPremium == true)
                    const PremiumBadge()
                  else
                    TextButton(
                      onPressed: () => context.push(RouteNames.paywall),
                      child: const Text('Premium'),
                    ),
                ],
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          const SizedBox(height: 16),

          AppCard(
            child: Column(
              children: [
                _tile(Icons.workspace_premium_outlined, 'Premiumプラン',
                    onTap: () => context.push(RouteNames.paywall)),
                const Divider(height: 1),
                // 課金スタブ：v1はUIからPremium切替可能
                userAsync.maybeWhen(
                  data: (u) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppColors.primary,
                    secondary: const Icon(Icons.science_outlined,
                        color: AppColors.primaryDark),
                    title: const Text('Premium（開発用スタブ）'),
                    subtitle: const Text('課金連携前の動作確認用'),
                    value: u?.isPremium ?? false,
                    onChanged: (v) async {
                      await ref
                          .read(billingRepositoryProvider)
                          .setPlan(v ? 'premium' : 'free');
                      ref.invalidate(currentProfileProvider);
                    },
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          AppCard(
            child: Column(
              children: [
                _tile(Icons.location_on_outlined, '地域設定'),
                const Divider(height: 1),
                _tile(Icons.privacy_tip_outlined, 'プライバシー',
                    subtitle: '正確な住所は保存しません'),
                const Divider(height: 1),
                _tile(Icons.info_outline, 'バージョン', trailing: 'v1.0.0'),
              ],
            ),
          ),
          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(authRepositoryProvider).signOut();
              if (context.mounted) context.go(RouteNames.auth);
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
