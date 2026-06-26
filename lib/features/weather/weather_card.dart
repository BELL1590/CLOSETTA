import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/weather_forecast.dart';
import '../../shared/widgets/section_card.dart';

/// WeatherCard（仕様書 6.5）
class WeatherCard extends StatelessWidget {
  final WeatherForecast weather;
  const WeatherCard({super.key, required this.weather});

  IconData get _icon {
    final label = weather.weatherLabel ?? '';
    if (label.contains('雨')) return Icons.umbrella;
    if (label.contains('雪')) return Icons.ac_unit;
    if (label.contains('くもり')) return Icons.cloud_outlined;
    if (label.contains('晴')) return Icons.wb_sunny_outlined;
    return Icons.cloud_queue;
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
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
                    Text(
                      weather.areaLabel ?? '地域未設定',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      weather.weatherLabel ?? '--',
                      style: const TextStyle(color: AppColors.textSub),
                    ),
                  ],
                ),
              ),
              Text(
                '${weather.temperature?.round() ?? '--'}℃',
                style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            children: [
              _meta('最高', '${weather.tempMax?.round() ?? '--'}℃'),
              _meta('最低', '${weather.tempMin?.round() ?? '--'}℃'),
              _meta('降水', '${weather.precipitationProbability?.round() ?? '--'}%'),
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
                  child: Text(weather.clothingHint,
                      style: const TextStyle(
                          fontSize: 13, height: 1.5, color: AppColors.textMain)),
                ),
              ],
            ),
          ),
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
            style: const TextStyle(
                fontWeight: FontWeight.w700, fontSize: 13)),
      ],
    );
  }
}
