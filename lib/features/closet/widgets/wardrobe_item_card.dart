import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/widgets/wardrobe_image.dart';

/// クローゼット一覧のアイテムカード（Phase UI-2 §9）。
///
/// 画像を主役にした白カード。複数選択・長押しは廃止し、
/// カード全体タップで詳細画面へ遷移する。
class WardrobeItemCard extends StatelessWidget {
  final WardrobeItem item;
  final VoidCallback onTap;

  const WardrobeItemCard({
    super.key,
    required this.item,
    required this.onTap,
  });

  static const double radius = 20;

  /// 画像領域の比率（おおよそ 4:5）。
  static const double imageAspect = 4 / 5;

  static const double _titleSize = 13;
  static const double _subSize = 11;
  static const double _verticalPadding = 10;

  /// 文字領域の高さ（フォント拡大に追従させ、グリッドの行高計算に使う）。
  /// 名前2行 + カテゴリ1行 + 補助情報1行 + 上下余白。
  static double textBlockHeight(TextScaler scaler) {
    final title = scaler.scale(_titleSize) * 1.25 * 2;
    final sub = scaler.scale(_subSize) * 1.4 * 2;
    return title + sub + 4 + _verticalPadding * 2;
  }

  String get _title => (item.itemName != null && item.itemName!.isNotEmpty)
      ? item.itemName!
      : item.mainCategory;

  /// 補助情報は1つだけ（着用回数）。詰め込みすぎない。
  String get _wearLabel => item.wearCount > 0 ? '着用${item.wearCount}回' : '未着用';

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);

    return Semantics(
      button: true,
      label: '$_title、${item.mainCategory}、$_wearLabel',
      child: Material(
        color: ClosettaBrand.surface,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 画像（取得中・失敗・未設定はすべて WardrobeImage 側で
              // カテゴリ別プレースホルダーへフォールバックする）。
              // 高さはグリッド側で 4:5 になるよう行高を計算している。
              Expanded(
                child: ColoredBox(
                  color: ClosettaBrand.secondarySurface,
                  child: WardrobeImage(
                    item: item,
                    preferThumbnail: true,
                    radius: 0,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    12, _verticalPadding, 12, _verticalPadding),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: _titleSize,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.mainCategory,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: _subSize,
                        height: 1.4,
                        color: ClosettaBrand.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _wearLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: _subSize,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: ClosettaBrand.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
