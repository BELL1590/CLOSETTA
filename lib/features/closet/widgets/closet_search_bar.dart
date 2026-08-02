import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers.dart';

/// クローゼットの検索バー（Phase 5.19 / 5.24.2）。
/// 角丸・テーマカラー追従。コントローラは呼び出し側が保持し、条件クリアで clear する。
class ClosetSearchBar extends ConsumerWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const ClosetSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final hasText = controller.text.isNotEmpty;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(color: colors.textMain),
      decoration: InputDecoration(
        hintText: 'アイテム名・色・ブランドで検索',
        hintStyle: TextStyle(color: colors.textSubtle),
        prefixIcon: Icon(Icons.search, color: colors.textSubtle),
        suffixIcon: hasText
            ? IconButton(
                icon: Icon(Icons.close, size: 18, color: colors.textSubtle),
                tooltip: '検索をクリア',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              )
            : null,
        filled: true,
        fillColor: colors.inputBackground,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: colors.primary),
        ),
      ),
    );
  }
}
