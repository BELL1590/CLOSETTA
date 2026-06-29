import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'image_compression_service.dart';

/// アップロード結果。DBには storagePath を保存し、表示時に signed URL を生成する。
class SavedWardrobeImage {
  final String storagePath;
  final String? thumbnailStoragePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final int? width;
  final int? height;
  final String mimeType;
  final bool compressed;

  const SavedWardrobeImage({
    required this.storagePath,
    this.thumbnailStoragePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.width,
    required this.height,
    required this.mimeType,
    required this.compressed,
  });
}

/// Storage upload 時のエラー。
class WardrobeImageUploadException implements Exception {
  final String message;
  const WardrobeImageUploadException(this.message);
  @override
  String toString() => 'WardrobeImageUploadException: $message';
}

/// 圧縮 → Supabase Storage(private) への保存・signed URL生成・削除を担う。
/// service_role 等の秘密鍵は使わず、ログインユーザーの anon セッションのみ。
class WardrobeImageStorageService {
  static const bucket = 'wardrobe-images';

  final SupabaseClient _client;
  final ImageCompressionService _compression;

  WardrobeImageStorageService(this._client, this._compression);

  String originalPath(String userId, String itemId) =>
      '$userId/$itemId/original.jpg';
  String thumbnailPath(String userId, String itemId) =>
      '$userId/$itemId/thumb.jpg';
  String itemFolder(String userId, String itemId) => '$userId/$itemId';

  /// 圧縮してから original（必須）と thumb（任意）をアップロードする。
  Future<SavedWardrobeImage> uploadWardrobeImage({
    required String userId,
    required String itemId,
    required File file,
  }) async {
    // 圧縮（失敗時は例外 → 呼び出し側で登録を止める）
    final compressed = await _compression.compressForWardrobeUpload(file: file);

    final storage = _client.storage.from(bucket);
    final origPath = originalPath(userId, itemId);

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

    // サムネイル（任意・失敗しても original 登録は継続）
    String? thumbPath;
    final thumb = await _compression.createThumbnail(file: file);
    if (thumb != null) {
      final path = thumbnailPath(userId, itemId);
      try {
        await storage.uploadBinary(
          path,
          thumb.bytes,
          fileOptions:
              const FileOptions(upsert: true, contentType: 'image/jpeg'),
        );
        thumbPath = path;
      } catch (_) {
        thumbPath = null;
      }
    }

    return SavedWardrobeImage(
      storagePath: origPath,
      thumbnailStoragePath: thumbPath,
      originalSizeBytes: compressed.originalSizeBytes,
      compressedSizeBytes: compressed.compressedSizeBytes,
      width: compressed.width,
      height: compressed.height,
      mimeType: compressed.mimeType,
      compressed: true,
    );
  }

  /// 表示用の signed URL（期限付き）。DBには保存しない。
  Future<String> createSignedUrl(String storagePath,
      {int expiresInSeconds = 60 * 60}) {
    return _client.storage
        .from(bucket)
        .createSignedUrl(storagePath, expiresInSeconds);
  }

  /// アイテムの画像（original / thumb）をまとめて削除する。失敗は無視。
  Future<void> deleteItemImages(String userId, String itemId) async {
    try {
      await _client.storage.from(bucket).remove([
        originalPath(userId, itemId),
        thumbnailPath(userId, itemId),
      ]);
    } catch (_) {
      // 削除失敗でアプリを落とさない（孤児オブジェクトは後で掃除可能）
    }
  }
}
