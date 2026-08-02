import 'package:flutter/material.dart';

import '../../core/theme/closetta_brand.dart';
import '../../core/theme/design_tokens.dart';
import '../../data/models/wardrobe_item.dart';
import 'wardrobe_image.dart';

/// Phase UI-1 §8：CLOSETTA 共通UI部品。
///
/// 配色・角丸・余白はすべて [ClosettaBrand] / [DesignTokens] の固定値から
/// 導出する。画面側で色を直接指定しないこと（デザインは1種類に固定）。
///
/// カード（ClosettaCard）と見出し（ClosettaSectionHeader）は
/// `app_card.dart` の `AppCard` / `ClosettaSectionHeader` を使う。

/// 主ボタン（ピル・ローズ塗り・白文字）。
class ClosettaPrimaryButton extends StatelessWidget {
  const ClosettaPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  /// 横幅いっぱいに広げるか（false なら内容幅）。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton(
      onPressed: loading ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: Size(expand ? double.infinity : 0, 52),
      ),
      child: _ButtonContent(
        label: label,
        icon: icon,
        loading: loading,
        spinnerColor: Colors.white,
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 副ボタン（ピル・ベージュ面・濃いテキスト）。主ボタンより小さく見せる。
class ClosettaSecondaryButton extends StatelessWidget {
  const ClosettaSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final button = FilledButton(
      onPressed: loading ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: ClosettaBrand.secondarySurface,
        foregroundColor: ClosettaBrand.textPrimary,
        disabledBackgroundColor: ClosettaBrand.secondarySurface,
        disabledForegroundColor: ClosettaBrand.disabled,
        elevation: 0,
        minimumSize: Size(expand ? double.infinity : 0, 44),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      child: _ButtonContent(
        label: label,
        icon: icon,
        loading: loading,
        spinnerColor:
            enabled ? ClosettaBrand.textPrimary : ClosettaBrand.disabled,
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

class _ButtonContent extends StatelessWidget {
  const _ButtonContent({
    required this.label,
    required this.icon,
    required this.loading,
    required this.spinnerColor,
  });

  final String label;
  final IconData? icon;
  final bool loading;
  final Color spinnerColor;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return SizedBox(
        height: 20,
        width: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: spinnerColor),
      );
    }
    if (icon == null) {
      return Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// 小さなラベル用チップ（「AI提案」やカテゴリ件数など）。
/// [onTap] を渡すとタップ可能になる。
class ClosettaChip extends StatelessWidget {
  const ClosettaChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ??
        (selected ? ClosettaBrand.primary : ClosettaBrand.primarySoft);
    final fg =
        foregroundColor ?? (selected ? Colors.white : ClosettaBrand.primary);
    final radius = BorderRadius.circular(DesignTokens.chipRadius);

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
        ],
      ),
    );

    return Material(
      color: bg,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(onTap: onTap, borderRadius: radius, child: content),
    );
  }
}

/// 天気チップ（気温・天気アイコンをヘッダーに小さく置く）。
/// 天気が取れないときは [label] に案内文を入れて使う。
class ClosettaWeatherChip extends StatelessWidget {
  const ClosettaWeatherChip({
    super.key,
    required this.label,
    this.icon = Icons.wb_sunny_outlined,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(DesignTokens.chipRadius);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: ClosettaBrand.weatherAccent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: ClosettaBrand.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );

    return Material(
      color: ClosettaBrand.surface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(onTap: onTap, borderRadius: radius, child: content),
    );
  }
}

/// 空状態（アイコン・説明・任意のアクション）。
class ClosettaEmptyState extends StatelessWidget {
  const ClosettaEmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.description,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: ClosettaBrand.disabled),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 12, color: ClosettaBrand.textSecondary),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            ClosettaSecondaryButton(
              label: actionLabel!,
              onPressed: onAction,
              expand: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// アイテムのサムネイル（角丸・画像が無い/未取得でもプレースホルダーで表示）。
///
/// [item] が null のときは空枠（アイテム未登録・AI提案が無い場合）を出す。
class ClosettaItemThumbnail extends StatelessWidget {
  const ClosettaItemThumbnail({
    super.key,
    this.item,
    this.size,
    this.radius,
    this.onTap,
    this.semanticLabel,
  });

  final WardrobeItem? item;

  /// null なら親の制約いっぱいに広がる。
  final double? size;
  final double? radius;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? DesignTokens.chipRadius;
    final borderRadius = BorderRadius.circular(r);
    final current = item;

    Widget image = ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        color: ClosettaBrand.secondarySurface,
        width: size,
        height: size,
        child: current == null
            ? const Center(
                child: Icon(Icons.checkroom,
                    size: 28, color: ClosettaBrand.disabled),
              )
            : WardrobeImage(item: current, preferThumbnail: true, radius: r),
      ),
    );
    if (onTap != null) {
      image = Stack(
        children: [
          image,
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(onTap: onTap, borderRadius: borderRadius),
            ),
          ),
        ],
      );
    }
    return Semantics(
      label: semanticLabel,
      image: true,
      child: image,
    );
  }
}
