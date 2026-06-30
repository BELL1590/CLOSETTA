import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'image_compression_service.dart';
import 'wardrobe_image_storage_service.dart'
    show
        SavedWardrobeImage,
        WardrobeImageStorageService,
        WardrobeImageUploadException;

/// 購入予定メモ画像の Storage 保存・signed URL生成・削除（Phase 5.21）。
/// クローゼット画像と同じ圧縮方針を流用しつつ、専用 bucket でパスを分離する。
/// service_role 等の秘密鍵は使わず、ログインユーザーの anon セッションのみ。
class MemoImageStorageService {
  static const bucket = 'purchase-memo-images';

  final SupabaseClient _client;
  final ImageCompressionService _compression;

  MemoImageStorageService(this._client, this._compression);

  String originalPath(String userId, String memoId) =>
      '$userId/$memoId/original.jpg';
  String thumbnailPath(String userId, String memoId) =>
      '$userId/$memoId/thumb.jpg';

  /// 圧縮してから original（必須）と thumb（任意）をアップロードする。
  Future<SavedWardrobeImage> uploadMemoImage({
    required String userId,
    required String memoId,
    required File file,
  }) async {
    final compressed = await _compression.compressForWardrobeUpload(file: file);
    final storage = _client.storage.from(bucket);
    final origPath = originalPath(userId, memoId);

    try {
      await storage.uploadBinary(
        origPath,
        compressed.bytes,
        fileOptions:
            const FileOptions(upsert: true, contentType: 'image/jpeg'),
      );
    } catch (e) {
      throw WardrobeImageUploadException('画像のアップロードに失敗しました: $e');
    }

    String? thumbPath;
    int thumbBytes = 0;
    final thumb = await _compression.createThumbnail(file: file);
    if (thumb != null) {
      final path = thumbnailPath(userId, memoId);
      try {
        await storage.uploadBinary(
          path,
          thumb.bytes,
          fileOptions:
              const FileOptions(upsert: true, contentType: 'image/jpeg'),
        );
        thumbPath = path;
        thumbBytes = thumb.compressedSizeBytes;
      } catch (_) {
        thumbPath = null;
      }
    } else {
      try {
        await storage.remove([thumbnailPath(userId, memoId)]);
      } catch (_) {}
    }

    return SavedWardrobeImage(
      storagePath: origPath,
      thumbnailStoragePath: thumbPath,
      originalSizeBytes: compressed.originalSizeBytes,
      compressedSizeBytes: compressed.compressedSizeBytes,
      thumbnailSizeBytes: thumbBytes,
      width: compressed.width,
      height: compressed.height,
      mimeType: compressed.mimeType,
      compressed: true,
    );
  }

  /// 表示用 signed URL（期限付き）。DBには保存しない。
  Future<String> createSignedUrl(String storagePath,
      {int expiresInSeconds = 60 * 60 * 24}) {
    return _client.storage
        .from(bucket)
        .createSignedUrl(storagePath, expiresInSeconds);
  }

  /// original / thumb を削除する。対象が0件なら remove を呼ばない。
  Future<void> deleteMemoImages({
    String? imageStoragePath,
    String? thumbnailStoragePath,
  }) async {
    final paths = WardrobeImageStorageService.cleanObjectPaths(
        [imageStoragePath, thumbnailStoragePath]);
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths);
  }

  /// 複数 path を一括削除する（null/空/重複は除外）。
  Future<void> deleteObjects(Iterable<String?> paths) async {
    final clean = WardrobeImageStorageService.cleanObjectPaths(paths);
    if (clean.isEmpty) return;
    await _client.storage.from(bucket).remove(clean);
  }
}
