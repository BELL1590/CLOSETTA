import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';

/// バナー広告枠のプレースホルダ（mock / 開発確認用・固定ブランド化は UI-8 §21）。
///
/// 本番の実広告にはこのラベルを重ねない（AdBannerSlot が mock のときだけ使う）。
/// 強い枠線は付けず、高さは56前後に収める。
class AdBannerPlaceholder extends StatelessWidget {
  final double height;
  const AdBannerPlaceholder({super.key, this.height = 56});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ClosettaBrand.secondarySurface,
        borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
      ),
      child: const Text(
        '広告スペース',
        style: TextStyle(color: ClosettaBrand.textSecondary, fontSize: 12),
      ),
    );
  }
}
