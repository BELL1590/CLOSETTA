import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_colors.dart';

/// 購入価格入力（数値のみ）
class PriceInputField extends StatelessWidget {
  final TextEditingController controller;
  const PriceInputField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 6),
          child: Text('購入価格（円）',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: AppColors.textMain)),
        ),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            hintText: '例: 5900',
            prefixText: '¥ ',
          ),
        ),
      ],
    );
  }
}
