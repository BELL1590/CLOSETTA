import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// 天候適性タグの状態
class WeatherTagState {
  bool waterproof;
  bool warm;
  bool breathable;
  bool uv;
  bool travel;
  bool commute;

  WeatherTagState({
    this.waterproof = false,
    this.warm = false,
    this.breathable = false,
    this.uv = false,
    this.travel = false,
    this.commute = false,
  });
}

/// 天候適性タグ（防水/防寒/通気/UV対策/旅行向き/通勤向き）
class WeatherTagSelector extends StatelessWidget {
  final WeatherTagState state;
  final VoidCallback onChanged;
  const WeatherTagSelector({
    super.key,
    required this.state,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget tile(String label, bool value, ValueChanged<bool> set) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        activeThumbColor: AppColors.primary,
        title: Text(label),
        value: value,
        onChanged: (v) {
          set(v);
          onChanged();
        },
      );
    }

    return Column(
      children: [
        tile('防水性', state.waterproof, (v) => state.waterproof = v),
        tile('防寒性', state.warm, (v) => state.warm = v),
        tile('通気性', state.breathable, (v) => state.breathable = v),
        tile('UV対策', state.uv, (v) => state.uv = v),
        tile('旅行向き', state.travel, (v) => state.travel = v),
        tile('通勤向き', state.commute, (v) => state.commute = v),
      ],
    );
  }
}
