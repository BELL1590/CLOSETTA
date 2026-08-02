import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/models/wardrobe_item.dart';
import 'app_bottom_navigation.dart' show ItemThumbnail;

/// アイテム画像の表示。
/// - 一覧は thumbnail_storage_path を優先、詳細は image_storage_path を優先
/// - signed URL は storagePath 単位でキャッシュ（wardrobeSignedUrlProvider）
/// - 画像バイトは CachedNetworkImage（cacheKey=storagePath）でキャッシュ
/// - 登録/更新直後は一時ローカルプレビューで即表示
/// - 詳細では thumb を下地に出してから original へ自然に差し替え
/// - 取得失敗・未設定時はカテゴリ別 placeholder（クラッシュさせない）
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 0) 登録/更新直後の一時ローカルプレビュー（即時表示）
    final localPreview =
        ref.watch(recentImagePreviewCacheProvider).pathFor(item.id);
    if (localPreview != null &&
        localPreview.isNotEmpty &&
        File(localPreview).existsSync()) {
      return _file(localPreview);
    }

    final thumb = item.thumbnailStoragePath;
    final original = item.imageStoragePath;

    // 詳細（preferThumbnail=false）：original優先。thumbがあれば下地に使う。
    if (!preferThumbnail && _has(original)) {
      return _storageImage(ref, primary: original!, underlay: thumb);
    }

    final primary = preferThumbnail
        ? (_has(thumb) ? thumb : original)
        : (_has(original) ? original : thumb);
    if (_has(primary)) {
      return _storageImage(ref, primary: primary!, underlay: null);
    }

    // 旧 image_url（ネットワーク）
    if (_has(item.imageUrl)) {
      return _network(item.imageUrl!, cacheKey: item.imageUrl!);
    }
    // ローカルファイル（存在する場合のみ）
    if (_has(item.imageLocalPath) && File(item.imageLocalPath!).existsSync()) {
      return _file(item.imageLocalPath!);
    }
    return _placeholder();
  }

  bool _has(String? s) => s != null && s.isNotEmpty;

  /// storagePath を signed URL に解決して表示。underlay があればロード中の下地に使う。
  Widget _storageImage(WidgetRef ref,
      {required String primary, String? underlay}) {
    final urlAsync = ref.watch(wardrobeSignedUrlProvider(primary));
    final under = _has(underlay) ? _underlay(ref, underlay!) : _placeholder();
    return urlAsync.when(
      data: (url) => url == null
          ? _placeholder()
          : _network(url, cacheKey: primary, placeholder: under),
      loading: () => under,
      error: (_, __) => _placeholder(),
    );
  }

  /// 下地（thumb）。signed URL を解決して表示、無理なら placeholder。
  Widget _underlay(WidgetRef ref, String thumbPath) {
    final async = ref.watch(wardrobeSignedUrlProvider(thumbPath));
    return async.maybeWhen(
      data: (url) =>
          url == null ? _placeholder() : _network(url, cacheKey: thumbPath),
      orElse: () => _placeholder(),
    );
  }

  Widget _network(String url, {required String cacheKey, Widget? placeholder}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: url,
        cacheKey: cacheKey,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 200),
        placeholder: (_, __) => placeholder ?? _placeholder(),
        errorWidget: (_, __, ___) => _placeholder(),
      ),
    );
  }

  Widget _file(String path) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.file(
        File(path),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _placeholder(),
      ),
    );
  }

  Widget _placeholder() => ItemThumbnail(
      imageUrl: null, category: item.mainCategory, radius: radius);
}
