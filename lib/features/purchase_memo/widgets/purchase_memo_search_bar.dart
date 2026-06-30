import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// 購入予定メモの検索バー（Phase 5.23）。角丸・アイボリー背景の柔らかい印象。
/// コントローラは呼び出し側（画面State）が保持し、条件クリアで clear する。
class PurchaseMemoSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const PurchaseMemoSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final hasText = controller.text.isNotEmpty;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'アイテム名・ブランド・メモで検索',
        prefixIcon: const Icon(Icons.search, color: AppColors.textSub),
        suffixIcon: hasText
            ? IconButton(
                icon:
                    const Icon(Icons.close, size: 18, color: AppColors.textSub),
                tooltip: '検索をクリア',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              )
            : null,
        filled: true,
        fillColor: AppColors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: AppColors.primary),
        ),
      ),
    );
  }
}
