import 'package:flutter/material.dart';

import '../../core/theme/closetta_brand.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/design_tokens.dart';

/// 共通カード（Phase UI-1 §8 ClosettaCard）。
///
/// 白面・薄い境界線・大きな角丸・広い余白。デザインは1種類に固定。
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    const c = ColorTokens.brand;
    final radius = DesignTokens.brand.cardRadius;
    final cardColor = color ?? c.cardBackground;

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// 見出し（Phase UI-1 §8 ClosettaSectionHeader）。
/// 例: 「マイクローゼット」＋右側に「すべて見る」。
class ClosettaSectionHeader extends StatelessWidget {
  const ClosettaSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(actionLabel!,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ClosettaBrand.primary)),
          ),
      ],
    );
  }
}

/// 既存画面で使うセクション見出し（互換維持）。
class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const SectionTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Row(
        children: [
          Text(title, style: AppTextStyles.sectionTitle),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
