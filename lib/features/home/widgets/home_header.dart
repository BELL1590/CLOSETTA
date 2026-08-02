import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../data/models/weather_context.dart';
import '../../../shared/widgets/closetta_components.dart';
import 'ai_credit_chip.dart';

/// ホーム上部のヘッダー（Phase UI-1 §5）。
///
/// AppBar は使わず、背景と地続きにする（境界線・影を出さない）。
/// 日付 → あいさつ＋ユーザー名 → 天気チップ、の順に並べる。
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key, this.now});

  /// テストから日時を固定するための注入口（省略時は現在時刻）。
  final DateTime? now;

  static const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  static String dateLabel(DateTime d) =>
      '${d.month}月${d.day}日（${_weekdays[d.weekday - 1]}）';

  static String greeting(DateTime d) {
    final h = d.hour;
    if (h < 4) return 'こんばんは';
    if (h < 11) return 'おはようございます';
    if (h < 18) return 'こんにちは';
    return 'こんばんは';
  }

  /// 表示名が空のときも「あなた」で成立させる（名前未設定でも崩さない）。
  static String displayNameOf(String? raw) {
    final name = raw?.trim() ?? '';
    return name.isEmpty ? 'あなた' : name;
  }

  /// 天気チップの文言。取得できないときは設定への案内にする。
  static String weatherLabel(WeatherContext? w) {
    if (w == null) return '天気を設定する';
    final parts = <String>[
      if (w.conditionText != null && w.conditionText!.isNotEmpty)
        w.conditionText!,
      if (w.tempC != null) '${w.tempC!.round()}℃',
    ];
    return parts.isEmpty ? '天気を設定する' : parts.join(' ');
  }

  static IconData weatherIcon(WeatherContext? w) {
    if (w == null) return Icons.wb_cloudy_outlined;
    if (w.needsUmbrella) return Icons.umbrella_outlined;
    if (w.isCold) return Icons.ac_unit;
    if (w.isHot) return Icons.wb_sunny_outlined;
    return Icons.wb_sunny_outlined;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = now ?? DateTime.now();
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final weather = ref.watch(todayWeatherProvider).valueOrNull;
    final name = displayNameOf(profile?.displayName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateLabel(at),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${greeting(at)}、$name さん',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // AIクレジット残数（表示のみ・誘導カードは置かない）。
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: AiCreditChip(),
            ),
            IconButton(
              onPressed: () => context.push(RouteNames.settings),
              icon: const Icon(Icons.settings_outlined),
              color: ClosettaBrand.textSecondary,
              tooltip: '設定',
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ClosettaWeatherChip(
            label: weatherLabel(weather),
            icon: weatherIcon(weather),
            onTap: () => context.push(RouteNames.settings),
          ),
        ),
      ],
    );
  }
}
