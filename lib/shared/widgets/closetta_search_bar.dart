import 'package:flutter/material.dart';

import '../../core/theme/closetta_brand.dart';
import '../../core/theme/design_tokens.dart';

/// 共通の検索バー（Phase UI-2 §5 / UI-5 §14）。
///
/// クローゼット一覧と着用記録の両方で使う。検索ロジックは持たず、
/// 見た目と入力の受け渡しだけを担当する。
/// コントローラは呼び出し側が保持し、条件クリアで clear する。
class ClosettaSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const ClosettaSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hintText = 'アイテムを検索',
  });

  /// プレースホルダー（画面ごとに変えられる）。
  final String hintText;

  static const clearKey = Key('closettaSearchClear');

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(DesignTokens.chipRadius);
    final border = OutlineInputBorder(
      borderRadius: radius,
      borderSide: const BorderSide(color: ClosettaBrand.border),
    );

    // controller の変化でクリアボタンの出し分けを更新する。
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final hasText = value.text.isNotEmpty;
        return TextField(
          controller: controller,
          onChanged: onChanged,
          onSubmitted: onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: ClosettaBrand.textPrimary),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: const TextStyle(color: ClosettaBrand.textSecondary),
            prefixIcon:
                const Icon(Icons.search, color: ClosettaBrand.textSecondary),
            suffixIcon: hasText
                ? IconButton(
                    key: clearKey,
                    icon: const Icon(Icons.close,
                        size: 18, color: ClosettaBrand.textSecondary),
                    tooltip: '検索文字を消去',
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  )
                : null,
            filled: true,
            fillColor: ClosettaBrand.surface,
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: border,
            enabledBorder: border,
            focusedBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: const BorderSide(color: ClosettaBrand.primary),
            ),
          ),
        );
      },
    );
  }
}
