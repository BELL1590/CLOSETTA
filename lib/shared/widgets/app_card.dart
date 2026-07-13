import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';

/// 共通カードUI（丸角・枠線・余白多め）。
/// Phase 5.29：デザインスキンで装飾を切り替える。
/// - standard: 現行の丸角カード
/// - atelier: 布パッチ風（小さい角丸＋内側に躾糸のステッチ破線）
/// - notebook: シール調（インク太枠＋右下オフセットの硬い影）
class AppCard extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = ref.watch(designThemeProvider);
    final cardColor =
        color ?? Theme.of(context).cardTheme.color ?? AppColors.surface;

    Widget content = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(skin.cardRadius),
      child: Padding(padding: padding, child: child),
    );

    if (skin.hasStitch) {
      // 洋裁室：カード内側にステッチ（破線）を一周描く。
      final tokens = ref.watch(colorTokensProvider);
      content = CustomPaint(
        foregroundPainter: _StitchBorderPainter(
          color: tokens.border,
          inset: 6,
          radius: skin.cardRadius,
        ),
        child: content,
      );
    }

    if (skin.hasSoftShadow) {
      // Rose：白カード＋薄い境界線＋ごく弱いソフトシャドウ（強い黒影は禁止）。
      final tokens = ref.watch(colorTokensProvider);
      return Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(skin.cardRadius),
          border: Border.all(
            color: tokens.border,
            width: skin.cardBorderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: content),
      );
    }

    if (skin.hasHardShadow) {
      // 手帳：Card の影ではなくシール調のオフセット硬影を使う。
      final tokens = ref.watch(colorTokensProvider);
      return Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(skin.cardRadius),
          border: Border.all(
            color: tokens.textMain,
            width: skin.cardBorderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: tokens.textMain.withValues(alpha: 0.16),
              offset: const Offset(3, 3),
              blurRadius: 0,
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: content),
      );
    }

    return Card(
      // color 未指定なら CardTheme（= テーマカラーの cardBackground）に従う。
      color: cardColor,
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

/// 躾糸のステッチ（破線の角丸枠）を描くペインタ。洋裁室スキン用。
class _StitchBorderPainter extends CustomPainter {
  final Color color;
  final double inset;
  final double radius;

  const _StitchBorderPainter({
    required this.color,
    required this.inset,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= inset * 2 || size.height <= inset * 2) return;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Path を等間隔に区切って破線として描画する。
    const dash = 4.0;
    const gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_StitchBorderPainter oldDelegate) =>
      color != oldDelegate.color ||
      inset != oldDelegate.inset ||
      radius != oldDelegate.radius;
}

/// セクション見出し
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
