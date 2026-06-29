import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/models/wardrobe_item.dart';
import 'app_bottom_navigation.dart' show ItemThumbnail;

/// アイテム画像の表示。private bucket の storage path は signed URL を生成して表示し、
/// 失敗時・未設定時はカテゴリ別 placeholder を表示する（クラッシュさせない）。
///
/// 表示優先順位（§14.2）:
///   一覧: thumbnail_storage_path → image_storage_path → image_url → local → placeholder
///   詳細: image_storage_path → thumbnail_storage_path → image_url → local → placeholder
class WardrobeImage extends ConsumerWidget {
  final WardrobeItem item;
  final bool preferThumbnail;
  final double radius;

  const WardrobeImage({
    super.key,
    required this.item,
    this.preferThumbnail = false,
    this.radius = 16,
  });

  String? get _storagePath {
    if (preferThumbnail) {
      return item.thumbnailStoragePath ?? item.imageStoragePath;
    }
    return item.imageStoragePath ?? item.thumbnailStoragePath;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = _storagePath;

    // 1) Storage path → signed URL
    if (path != null && path.isNotEmpty) {
      final urlAsync = ref.watch(wardrobeSignedUrlProvider(path));
      return urlAsync.when(
        data: (url) => _network(url), // url=null なら placeholder
        loading: () => _placeholder(),
        error: (_, __) => _placeholder(),
      );
    }

    // 2) 旧 image_url（ネットワーク）
    if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      return _network(item.imageUrl);
    }

    // 3) ローカルファイル（存在する場合のみ）
    final local = item.imageLocalPath;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(local),
          fit: BoxFit.cover,
          width: double.infinity,
          errorBuilder: (_, __, ___) => _placeholder(),
        ),
      );
    }

    // 4) placeholder
    return _placeholder();
  }

  Widget _network(String? url) =>
      ItemThumbnail(imageUrl: url, category: item.mainCategory, radius: radius);

  Widget _placeholder() =>
      ItemThumbnail(imageUrl: null, category: item.mainCategory, radius: radius);
}
