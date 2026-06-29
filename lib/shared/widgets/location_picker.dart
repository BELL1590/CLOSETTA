import 'package:flutter/material.dart';

import '../../core/constants/weather_constants.dart';
import '../../core/theme/app_colors.dart';
import '../data/japan_municipalities.dart';

/// 地域選択（都道府県 → 市区町村）の共通Widget。
/// Onboarding / Settings の地域変更で再利用できる。
/// - 都道府県未選択時は市区町村フィールドを disabled
/// - 都道府県を変更したら市区町村は親側で null にリセットする想定
class LocationPicker extends StatelessWidget {
  final String? prefecture;
  final String? city;
  final ValueChanged<String> onPrefectureChanged;
  final ValueChanged<String> onCityChanged;

  const LocationPicker({
    super.key,
    required this.prefecture,
    required this.city,
    required this.onPrefectureChanged,
    required this.onCityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cityEnabled = prefecture != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PickerField(
          key: const Key('prefecture_field'),
          label: '都道府県',
          value: prefecture,
          placeholder: '選択してください',
          enabled: true,
          onTap: () => _openPicker(
            context,
            title: '都道府県を選択',
            options: WeatherConstants.prefectures,
            onSelected: onPrefectureChanged,
          ),
        ),
        const SizedBox(height: 16),
        _PickerField(
          key: const Key('city_field'),
          label: '市区町村',
          value: city,
          placeholder: cityEnabled ? '選択してください' : '都道府県を選択してください',
          enabled: cityEnabled,
          onTap: cityEnabled
              ? () => _openPicker(
                    context,
                    title: '市区町村を選択',
                    options: JapanMunicipalities.of(prefecture!),
                    onSelected: onCityChanged,
                  )
              : null,
        ),
      ],
    );
  }

  Future<void> _openPicker(
    BuildContext context, {
    required String title,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) =>
          _SearchablePicker(title: title, options: options),
    );
    if (selected != null) onSelected(selected);
  }
}

class _PickerField extends StatelessWidget {
  final String label;
  final String? value;
  final String placeholder;
  final bool enabled;
  final VoidCallback? onTap;

  const _PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: enabled,
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: Text(
          value ?? placeholder,
          style: TextStyle(
            color: value != null
                ? AppColors.textMain
                : AppColors.textSub,
          ),
        ),
      ),
    );
  }
}

/// 検索付き選択シート。
class _SearchablePicker extends StatefulWidget {
  final String title;
  final List<String> options;
  const _SearchablePicker({required this.title, required this.options});

  @override
  State<_SearchablePicker> createState() => _SearchablePickerState();
}

class _SearchablePickerState extends State<_SearchablePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = _query.isEmpty
        ? widget.options
        : widget.options
            .where((o) => o.contains(_query.trim()))
            .toList(growable: false);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(widget.title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              autofocus: false,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '検索',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('該当する地域がありません'))
                : ListView.builder(
                    controller: scrollController,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(filtered[i]),
                      onTap: () => Navigator.of(context).pop(filtered[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
