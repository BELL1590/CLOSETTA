import 'dart:io';
import 'dart:math' as math;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'image_compression_service.dart';

/// アップロード結果。DBには storagePath を保存し、表示時に signed URL を生成する。
class SavedWardrobeImage {
  final String storagePath;
  final String? thumbnailStoragePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final int thumbnailSizeBytes;
  final int? width;
  final int? height;
  final String mimeType;
  final bool compressed;

  const SavedWardrobeImage({
    required this.storagePath,
    this.thumbnailStoragePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    this.thumbnailSizeBytes = 0,
    required this.width,
    required this.height,
    required this.mimeType,
    required this.compressed,
  });

  /// Storage 使用量に数える合計バイト（original 圧縮後 + thumb）。
  int get totalStorageBytes => compressedSizeBytes + thumbnailSizeBytes;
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
    int thumbBytes = 0;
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
        thumbBytes = thumb.compressedSizeBytes;
      } catch (_) {
        thumbPath = null;
      }
    } else {
      // 今回 thumb を生成できなかった場合、過去の thumb が残らないよう削除（孤児対策）
      try {
        await storage.remove([thumbnailPath(userId, itemId)]);
      } catch (_) {
        // 残っていなければ何もしない
      }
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

  /// 表示用の signed URL（期限付き）。DBには保存しない。
  /// 体感速度のため期限は長め（24時間）。アプリ内 cache TTL は別途23時間。
  Future<String> createSignedUrl(String storagePath,
      {int expiresInSeconds = 60 * 60 * 24}) {
    return _client.storage
        .from(bucket)
        .createSignedUrl(storagePath, expiresInSeconds);
  }

  /// bucket 内 path のリストを正規化（null/空を除外し重複排除）。
  /// remove に渡す前のクリーニング。テスト可能なよう static で公開する。
  static List<String> cleanObjectPaths(Iterable<String?> paths) {
    return paths
        .whereType<String>()
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toSet()
        .toList();
  }

  /// 保存済みの storage path（original / thumb）を指定して削除する。
  /// 対象が0件なら remove を呼ばない。例外は呼び出し側で扱う。
  Future<void> deleteWardrobeImages({
    String? imageStoragePath,
    String? thumbnailStoragePath,
  }) async {
    final paths =
        cleanObjectPaths([imageStoragePath, thumbnailStoragePath]);
    if (paths.isEmpty) return;
    await _client.storage.from(bucket).remove(paths);
  }

  /// 複数 path を一括削除する（null/空/重複は除外し、chunk 分割して remove）。
  Future<void> deleteObjects(Iterable<String?> paths,
      {int chunkSize = 100}) async {
    final clean = cleanObjectPaths(paths);
    if (clean.isEmpty) return;
    for (var i = 0; i < clean.length; i += chunkSize) {
      final end = math.min(i + chunkSize, clean.length);
      await _client.storage.from(bucket).remove(clean.sublist(i, end));
    }
  }
}
