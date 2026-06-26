import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// アイテムサムネイル（画像なしはカテゴリ別アイコンのプレースホルダ）
class ItemThumbnail extends StatelessWidget {
  final String? imageUrl;
  final String category;
  final double radius;

  const ItemThumbnail({
    super.key,
    required this.imageUrl,
    required this.category,
    this.radius = 16,
  });

  IconData get _icon {
    switch (category) {
      case 'トップス':
        return Icons.dry_cleaning_outlined;
      case 'ボトムス':
        return Icons.architecture;
      case 'アウター':
        return Icons.checkroom;
      case '靴':
        return Icons.ice_skating_outlined;
      case 'バッグ':
        return Icons.shopping_bag_outlined;
      case '雨具':
        return Icons.umbrella_outlined;
      case '防寒具':
        return Icons.ac_unit;
      default:
        return Icons.diamond_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: AppColors.background,
        width: double.infinity,
        child: (imageUrl != null && imageUrl!.isNotEmpty)
            ? CachedNetworkImage(
                imageUrl: imageUrl!,
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    const Center(child: CircularProgressIndicator()),
                errorWidget: (_, __, ___) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Center(
      child: Icon(_icon, size: 40, color: AppColors.accent),
    );
  }
}
