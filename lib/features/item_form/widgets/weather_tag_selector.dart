import 'package:flutter/material.dart';

import 'item_form_parts.dart';

/// 天候適性タグの状態（DB列・保存ロジックは変更しない）。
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

/// アイテムの特徴（防水/防寒/通気/UV対策/旅行向き/通勤向き）。
/// Phase UI-3 §11：ピル型チップの複数選択にする（項目は既存のまま）。
class WeatherTagSelector extends StatelessWidget {
  final WeatherTagState state;
  final VoidCallback onChanged;
  const WeatherTagSelector({
    super.key,
    required this.state,
    required this.onChanged,
  });

  static Key chipKey(String label) => Key('itemFormFeature:$label');

  @override
  Widget build(BuildContext context) {
    final entries = <(String, bool Function(), void Function(bool))>[
      ('防水性', () => state.waterproof, (v) => state.waterproof = v),
      ('防寒性', () => state.warm, (v) => state.warm = v),
      ('通気性', () => state.breathable, (v) => state.breathable = v),
      ('UV対策', () => state.uv, (v) => state.uv = v),
      ('旅行向き', () => state.travel, (v) => state.travel = v),
      ('通勤向き', () => state.commute, (v) => state.commute = v),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, get, set) in entries)
          ClosettaOptionChip(
            key: chipKey(label),
            label: label,
            selected: get(),
            onTap: () {
              set(!get());
              onChanged();
            },
          ),
      ],
    );
  }
}
