import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'item_form_parts.dart';

/// 購入価格入力（数値のみ・Phase UI-3 §10.2）。
/// パースは既存の PriceUtils.parse に委ねる（保存ロジックは変更しない）。
class PriceInputField extends StatelessWidget {
  final TextEditingController controller;
  const PriceInputField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ItemFormField(
      label: '購入価格（円）',
      controller: controller,
      hint: '例：5900',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      prefixText: '¥ ',
    );
  }
}
