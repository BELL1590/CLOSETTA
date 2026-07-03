import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../shared/widgets/app_card.dart';
import '../models/admin_dashboard_summary.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_metric_tile.dart';
import '../widgets/admin_status_chip.dart';

/// 管理ダッシュボード（Phase 5.29）。閲覧のみ・管理操作は置かない。
/// 表示は管理者のみ（非管理者が直接遷移しても集計は出さず設定へ戻す）。
class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  static const _tabs = ['概要', 'ユーザー', '利用状況', 'クレジット', 'システム'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final isAdmin = ref.watch(adminStatusProvider);

    // 非管理者（判定中含む）には集計を一切出さない。
    // ここはUI防御であり、本当の防御は Edge Function 側の admin_users 確認（403）。
    if (isAdmin.valueOrNull != true) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(title: const Text('管理ダッシュボード')),
        body: Center(
          child: isAdmin.isLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('権限がありません'),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => context.go(RouteNames.settings),
                      child: const Text('設定へ戻る'),
                    ),
                  ],
                ),
        ),
      );
    }

    final summaryAsync = ref.watch(adminDashboardProvider);

    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          title: const Text('管理ダッシュボード'),
          actions: [
            IconButton(
              tooltip: '更新',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(adminDashboardProvider),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: colors.primaryDark,
            unselectedLabelColor: colors.textSubtle,
            indicatorColor: colors.primary,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        body: summaryAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _ErrorView(
            onRetry: () => ref.invalidate(adminDashboardProvider),
          ),
          data: (s) => TabBarView(
            children: [
              _OverviewTab(s: s),
              _UsersTab(s: s),
              _UsageTab(s: s),
              _CreditsTab(s: s),
              _SystemTab(s: s),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('集計の取得に失敗しました'),
          const SizedBox(height: 12),
          TextButton(onPressed: onRetry, child: const Text('再読み込み')),
        ],
      ),
    );
  }
}

/// Pull to refresh 付きの共通タブ本体。
class _AdminTabBody extends ConsumerWidget {
  final List<Widget> children;
  const _AdminTabBody({required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(adminDashboardProvider);
        await ref.read(adminDashboardProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: children,
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  final AdminDashboardSummary s;
  const _OverviewTab({required this.s});

  @override
  Widget build(BuildContext context) {
    return _AdminTabBody(children: [
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: '総ユーザー数',
              value: '${s.totalUsers}',
              icon: Icons.people_outline),
          AdminMetricTile(
              label: '今日の新規登録',
              value: '${s.newUsersToday}',
              icon: Icons.person_add_alt_outlined),
          AdminMetricTile(
              label: '7日間の新規登録',
              value: '${s.newUsers7d}',
              icon: Icons.calendar_today_outlined),
        ]),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: 'Free人数',
              value: '${s.freeUsers}',
              icon: Icons.person_outline),
          AdminMetricTile(
              label: 'Premium人数',
              value: '${s.premiumUsers}',
              icon: Icons.workspace_premium_outlined),
        ]),
      ),
      const SizedBox(height: 16),
      if (s.generatedAt.isNotEmpty)
        Text('最終更新：${s.generatedAt}',
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
    ]);
  }
}

class _UsersTab extends StatelessWidget {
  final AdminDashboardSummary s;
  const _UsersTab({required this.s});

  @override
  Widget build(BuildContext context) {
    return _AdminTabBody(children: [
      AppCard(
        child: Column(children: [
          AdminMetricTile(label: '総ユーザー数', value: '${s.totalUsers}'),
          AdminMetricTile(label: 'Free人数', value: '${s.freeUsers}'),
          AdminMetricTile(label: 'Premium人数', value: '${s.premiumUsers}'),
        ]),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: 'Onboarding完了', value: '${s.onboardingCompleted}'),
          AdminMetricTile(
              label: 'Onboarding未完了', value: '${s.onboardingNotCompleted}'),
          AdminMetricTile(label: '天気設定ON', value: '${s.weatherEnabled}'),
        ]),
      ),
    ]);
  }
}

class _UsageTab extends StatelessWidget {
  final AdminDashboardSummary s;
  const _UsageTab({required this.s});

  @override
  Widget build(BuildContext context) {
    return _AdminTabBody(children: [
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: '登録アイテム総数',
              value: '${s.wardrobeItems}',
              icon: Icons.checkroom_outlined),
          AdminMetricTile(
              label: '購入予定メモ総数',
              value: '${s.purchaseMemos}',
              icon: Icons.sticky_note_2_outlined),
          AdminMetricTile(
              label: 'コーデ保存数',
              value: '${s.outfits}',
              icon: Icons.style_outlined),
          AdminMetricTile(
              label: '着用ログ数',
              value: '${s.wearLogs}',
              icon: Icons.event_available_outlined),
        ]),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: '1人あたり平均アイテム数',
              value: s.avgItemsPerUser.toStringAsFixed(1)),
          AdminMetricTile(
              label: '1人あたり平均メモ数',
              value: s.avgMemosPerUser.toStringAsFixed(1)),
        ]),
      ),
    ]);
  }
}

class _CreditsTab extends StatelessWidget {
  final AdminDashboardSummary s;
  const _CreditsTab({required this.s});

  @override
  Widget build(BuildContext context) {
    return _AdminTabBody(children: [
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: '残クレジット合計',
              value: '${s.totalRemainingCredits}',
              icon: Icons.toll_outlined),
          AdminMetricTile(
              label: 'クレジット保有人数', value: '${s.usersWithCredits}'),
        ]),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(children: [
          AdminMetricTile(
              label: '今日のリワード付与',
              value: '${s.rewardCreditsGrantedToday}',
              icon: Icons.card_giftcard_outlined),
          AdminMetricTile(
              label: '7日間のリワード付与',
              value: '${s.rewardCreditsGranted7d}'),
        ]),
      ),
      // 手動付与・plan変更などの管理操作は置かない（Phase 5.29 方針）。
    ]);
  }
}

class _SystemTab extends StatelessWidget {
  final AdminDashboardSummary s;
  const _SystemTab({required this.s});

  @override
  Widget build(BuildContext context) {
    return _AdminTabBody(children: [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('環境'),
            AdminMetricTile(
                label: '現在の環境',
                value: s.environment.isEmpty ? '-' : s.environment),
            if (s.generatedAt.isNotEmpty)
              Text('generatedAt: ${s.generatedAt}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Edge Functions'),
            const Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AdminStatusChip(label: 'get-weather 使用中'),
                AdminStatusChip(label: 'grant-reward-credit 使用中'),
                AdminStatusChip(label: 'delete-account 使用中'),
                AdminStatusChip(label: 'admin-dashboard-summary 使用中'),
              ],
            ),
            const SizedBox(height: 8),
            AdminMetricTile(
                label: 'delete-account 稼働',
                value: s.deleteAccountFunctionAvailable ? 'OK' : '未確認'),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('既知課題'),
            const Text('・30日削除猶予は未実装（Phase 5.30候補）',
                style: TextStyle(fontSize: 13)),
            for (final n in s.notes)
              Text('・$n', style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    ]);
  }
}
