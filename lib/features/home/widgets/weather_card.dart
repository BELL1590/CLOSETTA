import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/weather_context.dart';
import '../../../shared/widgets/app_card.dart';

/// 今日の天気カード（WeatherContext 表示）
class WeatherCard extends StatelessWidget {
  final WeatherContext weather;
  const WeatherCard({super.key, required this.weather});

  IconData get _icon {
    final label = weather.conditionText ?? '';
    if (label.contains('雨')) return Icons.umbrella;
    if (label.contains('雪')) return Icons.ac_unit;
    if (label.contains('くもり') || label.contains('曇')) {
      return Icons.cloud_outlined;
    }
    if (label.contains('晴') || label.contains('快晴')) {
      return Icons.wb_sunny_outlined;
    }
    return Icons.cloud_queue;
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_icon, color: AppColors.primaryDark, size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(weather.areaLabel,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    Text(weather.conditionText ?? '--',
                        style: const TextStyle(color: AppColors.textSub)),
                  ],
                ),
              ),
              Text('${weather.tempC?.round() ?? '--'}℃',
                  style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryDark)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _meta('体感', '${weather.feelslikeC?.round() ?? '--'}℃'),
              _meta('最高', '${weather.maxTempC?.round() ?? '--'}℃'),
              _meta('最低', '${weather.minTempC?.round() ?? '--'}℃'),
              _meta('降水', '${weather.dailyChanceOfRain ?? '--'}%'),
              _meta('湿度', '${weather.humidity ?? '--'}%'),
              _meta('風', '${weather.windKph?.round() ?? '--'}km/h'),
              _meta('UV', '${weather.uv?.round() ?? '--'}'),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.tips_and_updates_outlined,
                    size: 18, color: AppColors.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(weather.outfitHint,
                      style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: AppColors.textMain)),
                ),
              ],
            ),
          ),
          // 3〜24時間前の直近キャッシュ（外部API失敗時）のみ控えめに案内。
          // 通常キャッシュ（isStale=false）は警告を出さない（PROD-1A）。
          if (weather.isStale) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(Icons.history, size: 14, color: AppColors.textSub),
                SizedBox(width: 6),
                Expanded(
                  child: Text('前回取得した天気情報を表示しています',
                      style: TextStyle(fontSize: 12, color: AppColors.textSub)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _meta(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label ',
            style: const TextStyle(color: AppColors.textSub, fontSize: 13)),
        Text(value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ],
    );
  }
}

/// 地域未設定時の案内カード
class WeatherSetRegionCard extends StatelessWidget {
  final VoidCallback? onTap;
  const WeatherSetRegionCard({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: const Row(
        children: [
          Icon(Icons.location_off_outlined, color: AppColors.textSub),
          SizedBox(width: 12),
          Expanded(
            child: Text('地域を設定すると、天気に合わせたコーデを提案できます。',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          Icon(Icons.chevron_right, color: AppColors.textSub),
        ],
      ),
    );
  }
}

/// 天気取得失敗時のカード
class WeatherUnavailableCard extends StatelessWidget {
  const WeatherUnavailableCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, color: AppColors.textSub),
          SizedBox(width: 12),
          Expanded(
            child: Text('天気情報を取得できませんでした。時間をおいて再度お試しください。',
                style: TextStyle(color: AppColors.textSub)),
          ),
        ],
      ),
    );
  }
}
