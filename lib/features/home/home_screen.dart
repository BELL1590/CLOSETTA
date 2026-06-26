import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/env.dart';
import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/weather_forecast.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/section_card.dart';
import '../weather/weather_card.dart';

/// 今日の天気（default_location があれば weather-fetch、無ければモック）
final homeWeatherProvider = FutureProvider<WeatherForecast>((ref) async {
  if (!Env.isConfigured) return WeatherForecast.mock();
  final user = await ref.watch(currentUserProvider.future);
  final locId = user?.defaultLocationId;
  if (locId == null || !(user?.weatherEnabled ?? true)) {
    return WeatherForecast.mock();
  }
  try {
    final w = await ref.read(aiRepositoryProvider).fetchWeather(locId);
    AnalyticsService.log(AnalyticsEvents.weatherCardViewed);
    return w;
  } catch (_) {
    return WeatherForecast.mock();
  }
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weatherAsync = ref.watch(homeWeatherProvider);
    final itemsAsync = ref.watch(allWardrobeItemsProvider);
    final creditAsync = ref.watch(creditBalanceProvider);
    final userAsync = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CLOSETTA'),
        actions: [
          creditAsync.maybeWhen(
            data: (c) => Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Row(
                  children: [
                    const Icon(Icons.auto_awesome,
                        size: 16, color: AppColors.primaryDark),
                    const SizedBox(width: 4),
                    Text('${c.total}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark)),
                  ],
                ),
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(homeWeatherProvider);
          ref.invalidate(allWardrobeItemsProvider);
          ref.invalidate(creditBalanceProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 天気カード
            weatherAsync.when(
              data: (w) => WeatherCard(weather: w),
              loading: () => const SectionCard(
                  child: Center(child: CircularProgressIndicator())),
              error: (_, __) => WeatherCard(weather: WeatherForecast.mock()),
            ),
            const SizedBox(height: 16),

            // 今日のコーデCTA
            SectionCard(
              color: AppColors.primary,
              onTap: () {
                AnalyticsService.log(AnalyticsEvents.aiOutfitButtonTapped);
                context.push(AppRoutes.aiOutfit);
              },
              child: Row(
                children: [
                  const Icon(Icons.auto_awesome, color: Colors.white, size: 28),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('今日のコーデを作る',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700)),
                        Text('登録した服から、天気に合わせてAIが提案します',
                            style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 統計カード
            itemsAsync.when(
              data: (items) {
                final total = items.length;
                final accessories = items
                    .where((i) => AppConstants.accessoryCategories
                        .contains(i.mainCategory))
                    .length;
                final unworn = items.where((i) => i.wearCount == 0).length;
                return Row(
                  children: [
                    _statCard('登録アイテム', '$total', Icons.checkroom),
                    const SizedBox(width: 12),
                    _statCard('小物', '$accessories', Icons.diamond_outlined),
                    const SizedBox(width: 12),
                    _statCard('未着用', '$unworn', Icons.bedtime_outlined),
                  ],
                );
              },
              loading: () => const SizedBox(
                  height: 90, child: Center(child: CircularProgressIndicator())),
              error: (_, __) => const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),

            // クイックアクション
            const SectionTitle('クイックアクション'),
            _quickActions(context),
            const SizedBox(height: 16),

            // Premium誘導
            userAsync.maybeWhen(
              data: (u) => (u != null && !u.isPremium)
                  ? SectionCard(
                      onTap: () => context.push(AppRoutes.paywall),
                      child: Row(
                        children: [
                          const Icon(Icons.workspace_premium_outlined,
                              color: AppColors.warning),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text('Premiumで広告なし・AIコーデを毎日たっぷり',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                          const Icon(Icons.chevron_right,
                              color: AppColors.textSub),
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

  Widget _statCard(String label, String value, IconData icon) {
    return Expanded(
      child: SectionCard(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: AppColors.primaryDark, size: 22),
            const SizedBox(height: 6),
            Text(value,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w800)),
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
          ],
        ),
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final actions = [
      (Icons.add_a_photo_outlined, '服を追加', () => context.push(AppRoutes.itemForm)),
      (Icons.diamond_outlined, '小物を追加', () => context.push(AppRoutes.itemForm)),
      (Icons.event_available_outlined, '着用記録', () => context.push(AppRoutes.wearLog)),
      (Icons.ios_share, '共有カード', () => context.push(AppRoutes.shareCard)),
    ];
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.85,
      children: actions
          .map((a) => SectionCard(
                padding: const EdgeInsets.all(8),
                onTap: a.$3,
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
