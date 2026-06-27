import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/weather_forecast.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../widgets/closet_summary_card.dart';
import '../widgets/credit_balance_card.dart';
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
              data: (w) => WeatherCard(weather: w),
              loading: () => const AppCard(
                  child: Center(child: CircularProgressIndicator())),
              error: (_, __) =>
                  const WeatherCard(weather: WeatherForecast()),
            ),
            const SizedBox(height: 16),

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

            creditAsync.maybeWhen(
              data: (c) => CreditBalanceCard(balance: c),
              orElse: () => const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),

            const SectionTitle('クイックアクション'),
            _quickActions(context),
            const SizedBox(height: 16),

            userAsync.maybeWhen(
              data: (u) => (u != null && !u.isPremium)
                  ? AppCard(
                      onTap: () => context.push(RouteNames.paywall),
                      child: Row(
                        children: const [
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

  Widget _quickActions(BuildContext context) {
    final actions = [
      (Icons.add_a_photo_outlined, '服を追加', RouteNames.itemForm),
      (Icons.diamond_outlined, '小物を追加', RouteNames.itemForm),
      (Icons.event_available_outlined, '着用記録', RouteNames.wearLog),
      (Icons.ios_share, '共有カード', RouteNames.shareCard),
    ];
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.85,
      children: actions
          .map((a) => AppCard(
                padding: const EdgeInsets.all(8),
                onTap: () => context.push(a.$3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(a.$1, color: AppColors.primaryDark),
                    const SizedBox(height: 6),
                    Text(a.$2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ))
          .toList(),
    );
  }
}
