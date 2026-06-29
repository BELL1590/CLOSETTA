import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../widgets/closet_summary_card.dart';
import '../widgets/onboarding_progress_card.dart';
import '../widgets/quick_action_grid.dart';
import '../widgets/today_outfit_card.dart';
import '../widgets/weather_card.dart';

/// HomeScreen
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weatherAsync = ref.watch(todayWeatherProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final creditAsync = ref.watch(creditBalanceProvider);
    final userAsync = ref.watch(currentProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CLOSETTA'),
        actions: [
          creditAsync.maybeWhen(
            data: (c) => Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Row(children: [
                  const Icon(Icons.auto_awesome,
                      size: 16, color: AppColors.primaryDark),
                  const SizedBox(width: 4),
                  Text('${c.total}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark)),
                ]),
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(todayWeatherProvider);
          ref.invalidate(allItemsProvider);
          ref.invalidate(creditBalanceProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            weatherAsync.when(
              data: (w) {
                if (w != null) return WeatherCard(weather: w);
                // null=地域未設定 or 取得失敗。プロフィールの地域有無で出し分け。
                final hasRegion = userAsync.maybeWhen(
                  data: (u) =>
                      (u?.prefecture != null && u!.prefecture!.isNotEmpty),
                  orElse: () => false,
                );
                return hasRegion
                    ? const WeatherUnavailableCard()
                    : WeatherSetRegionCard(
                        onTap: () => context.go(RouteNames.settings),
                      );
              },
              loading: () => const AppCard(
                  child: Center(child: CircularProgressIndicator())),
              error: (_, __) => const WeatherUnavailableCard(),
            ),
            const SizedBox(height: 16),

            // 次にやるべき行動カード（§6.2）
            itemsAsync.maybeWhen(
              data: (items) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: OnboardingProgressCard(
                  items: items,
                  onAddItem: () => context.push(RouteNames.itemForm),
                  onCreateOutfit: () {
                    ref
                        .read(analyticsServiceProvider)
                        .log(AppEvents.aiOutfitButtonTapped);
                    context.push(RouteNames.aiOutfit);
                  },
                ),
              ),
              orElse: () => const SizedBox.shrink(),
            ),

            TodayOutfitCard(onTap: () {
              ref.read(analyticsServiceProvider).log(AppEvents.aiOutfitButtonTapped);
              context.push(RouteNames.aiOutfit);
            }),
            const SizedBox(height: 16),

            itemsAsync.when(
              data: (items) => ClosetSummaryCard(items: items),
              loading: () => const SizedBox(
                  height: 90, child: Center(child: CircularProgressIndicator())),
              error: (_, __) => const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),

            // AIクレジット残数はAppBar右上に集約（本文の重複カードは削除：Phase 5.8）
            const SectionTitle('クイックアクション'),
            const QuickActionGrid(),
            const SizedBox(height: 16),

            userAsync.maybeWhen(
              data: (u) => (u != null && !u.isPremium)
                  ? AppCard(
                      onTap: () => context.push(RouteNames.paywall),
                      child: const Row(
                        children: [
                          Icon(Icons.workspace_premium_outlined,
                              color: AppColors.warning),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text('Premiumで広告なし・AIコーデを毎日たっぷり',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                          Icon(Icons.chevron_right, color: AppColors.textSub),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
              orElse: () => const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

}
