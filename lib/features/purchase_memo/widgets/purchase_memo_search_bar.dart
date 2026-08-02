import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers.dart';

/// 購入予定メモの検索バー（Phase 5.23 / 5.24.2）。角丸・テーマカラー追従。
/// コントローラは呼び出し側（画面State）が保持し、条件クリアで clear する。
class PurchaseMemoSearchBar extends ConsumerWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const PurchaseMemoSearchBar({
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
        hintText: 'アイテム名・ブランド・メモで検索',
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
