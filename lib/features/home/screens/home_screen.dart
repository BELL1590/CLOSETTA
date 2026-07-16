import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import 'rose_home_view.dart';
import '../../ads/widgets/ad_banner_slot.dart';
import '../widgets/ai_credit_chip.dart';
import '../widgets/closet_summary_card.dart';
import '../widgets/quick_action_grid.dart';
import '../widgets/today_outfit_card.dart';
import '../widgets/weather_card.dart';

/// HomeScreen（Phase 5.18：1画面で使える操作中心UI）
/// 天気 → メインCTA → サマリー → クイックアクション → 広告枠（下部）。
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-2）。
    // 既存スキンは従来ホームを維持し、ロジックは RoseHomeView と共有する。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return const RoseHomeView();
    }

    final weatherAsync = ref.watch(todayWeatherProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final userAsync = ref.watch(currentProfileProvider);
    final tokens = ref.watch(designTokensProvider);
    final colors = ref.watch(colorTokensProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('CLOSETTA'),
        // 右上に小さなAIクレジット残数チップのみ（CTA/誘導カードは出さない）
        actions: const [AiCreditChip()],
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              tokens.screenPadding, 12, tokens.screenPadding, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 通常端末では収まる。小画面/フォント拡大時の安全策としてのみスクロール。
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. 天気カード
                      weatherAsync.when(
                        data: (w) {
                          if (w != null) return WeatherCard(weather: w);
                          final hasRegion = userAsync.maybeWhen(
                            data: (u) => (u?.prefecture != null &&
                                u!.prefecture!.isNotEmpty),
                            orElse: () => false,
                          );
                          return hasRegion
                              ? const WeatherUnavailableCard()
                              : WeatherSetRegionCard(
                                  onTap: () => context.go(RouteNames.settings),
                                );
                        },
                        // 取得中もカード自体は表示する（天気カードを消さない）
                        loading: () => const AppCard(
                          child: SizedBox(
                            height: 120,
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 10),
                                  Text('天気情報を取得中です'),
                                ],
                              ),
                            ),
                          ),
                        ),
                        error: (_, __) => const WeatherUnavailableCard(),
                      ),
                      SizedBox(height: tokens.sectionGap),

                      // 2. メインCTA
                      TodayOutfitCard(
                          color: colors.primary,
                          onTap: () {
                            ref
                                .read(analyticsServiceProvider)
                                .log(AppEvents.aiOutfitButtonTapped);
                            context.push(RouteNames.aiOutfit);
                          }),
                      SizedBox(height: tokens.sectionGap),

                      // 3. サマリーカード3つ
                      itemsAsync.when(
                        data: (items) => ClosetSummaryCard(items: items),
                        loading: () => const SizedBox(
                          height: 90,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (_, __) => const SizedBox.shrink(),
                      ),
                      SizedBox(height: tokens.sectionGap),

                      // 4. クイックアクション
                      const SectionTitle('クイックアクション'),
                      const QuickActionGrid(),
                    ],
                  ),
                ),
              ),

              // 5. バナー広告枠（クイックアクションの下・BottomNavigationの上）
              // 中央ゲートで判定：plan 不明/Premium は何も出さない（PROD-3）
              const SizedBox(height: 10),
              const AdBannerSlot(),
            ],
          ),
        ),
      ),
    );
  }
}
