import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/purchase_memo.dart';

/// 購入予定メモ画像の表示（Phase 5.21）。
/// - 一覧は thumbnail 優先、詳細は original 優先。
/// - signed URL は storagePath 単位でキャッシュ（memoSignedUrlProvider）。
/// - 未設定・失敗時はプレースホルダー（クラッシュさせない）。
class PurchaseMemoImage extends ConsumerWidget {
  final PurchaseMemo memo;
  final bool preferThumbnail;
  final double radius;

  const PurchaseMemoImage({
    super.key,
    required this.memo,
    this.preferThumbnail = true,
    this.radius = 12,
  });

  bool _has(String? s) => s != null && s.isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = memo.thumbnailStoragePath;
    final original = memo.imageStoragePath;
    final primary = preferThumbnail
        ? (_has(thumb) ? thumb : original)
        : (_has(original) ? original : thumb);

    if (_has(primary)) {
      final urlAsync = ref.watch(memoSignedUrlProvider(primary!));
      return urlAsync.when(
        data: (url) =>
            url == null ? _placeholder() : _network(url, cacheKey: primary),
        loading: () => _placeholder(),
        error: (_, __) => _placeholder(),
      );
    }
    if (_has(memo.imageUrl)) {
      return _network(memo.imageUrl!, cacheKey: memo.imageUrl!);
    }
    return _placeholder();
  }

  Widget _network(String url, {required String cacheKey}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: url,
        cacheKey: cacheKey,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 200),
        placeholder: (_, __) => _placeholder(),
        errorWidget: (_, __, ___) => _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.border),
      ),
      child: const Icon(Icons.shopping_bag_outlined,
          color: AppColors.accent, size: 28),
    );
  }
}
