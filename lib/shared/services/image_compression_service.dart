import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 圧縮結果。bytes はアップロード用の圧縮済みJPEGバイト列。
class CompressedImageResult {
  final Uint8List bytes;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final int? width;
  final int? height;
  final String mimeType;

  const CompressedImageResult({
    required this.bytes,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.width,
    required this.height,
    this.mimeType = 'image/jpeg',
  });
}

/// 画像の圧縮・リサイズ・EXIF除去に失敗したときに投げる。
class ImageCompressionException implements Exception {
  final String message;
  const ImageCompressionException(this.message);
  @override
  String toString() => 'ImageCompressionException: $message';
}

/// 圧縮プリセット（用途ごとの長辺・品質）。
/// 保存用（compressForWardrobeUpload の既定 1600/82）とは別枠で、
/// AIタグ付け送信用は軽量（Phase 5.33）にする。
class ImageCompressionPresets {
  ImageCompressionPresets._();

  /// AI画像タグ付け送信用：カテゴリ・色などの候補取得に十分な最小サイズ。
  /// 保存用画像の品質には影響しない（この値はタグ付け送信時のみ使用）。
  static const int taggingMaxLongSide = 512;
  static const int taggingQuality = 70;
}

/// アップロード前の画像圧縮を担うサービス（UIから分離）。
abstract class ImageCompressionService {
  /// original 用：長辺 maxLongSide 以内に縮小し JPEG(quality) で再エンコード。
  Future<CompressedImageResult> compressForWardrobeUpload({
    required File file,
    int maxLongSide = 1600,
    int quality = 82,
  });

  /// 一覧用サムネイル（生成できない場合は null）。
  Future<CompressedImageResult?> createThumbnail({
    required File file,
    int maxLongSide = 500,
    int quality = 75,
  });
}

/// package:image による純Dart実装。
/// JPEG再エンコードのため EXIF（位置情報含む）は出力に残らない。
class ImageImageCompressionService implements ImageCompressionService {
  const ImageImageCompressionService();

  @override
  Future<CompressedImageResult> compressForWardrobeUpload({
    required File file,
    int maxLongSide = 1600,
    int quality = 82,
  }) async {
    return _encode(file: file, maxLongSide: maxLongSide, quality: quality);
  }

  @override
  Future<CompressedImageResult?> createThumbnail({
    required File file,
    int maxLongSide = 500,
    int quality = 75,
  }) async {
    try {
      return await _encode(
          file: file, maxLongSide: maxLongSide, quality: quality);
    } catch (_) {
      // サムネイルは任意。失敗しても original があれば登録は継続させる。
      return null;
    }
  }

  Future<CompressedImageResult> _encode({
    required File file,
    required int maxLongSide,
    required int quality,
  }) async {
    final Uint8List original;
    try {
      original = await file.readAsBytes();
    } catch (e) {
      throw ImageCompressionException('画像ファイルを読み込めませんでした: $e');
    }
    if (original.isEmpty) {
      throw const ImageCompressionException('画像ファイルが空です');
    }

    img.Image? decoded;
    try {
      decoded = img.decodeImage(original);
    } catch (e) {
      // 不正なバイト列ではデコーダが例外を投げることがある
      throw ImageCompressionException('画像の形式を認識できませんでした: $e');
    }
    if (decoded == null) {
      throw const ImageCompressionException('画像の形式を認識できませんでした');
    }

    // EXIF の向きを反映してから除去（再エンコードで EXIF は落ちる）
    final oriented = img.bakeOrientation(decoded);

    final longSide =
        oriented.width >= oriented.height ? oriented.width : oriented.height;
    final resized = longSide > maxLongSide
        ? img.copyResize(
            oriented,
            width: oriented.width >= oriented.height ? maxLongSide : null,
            height: oriented.height > oriented.width ? maxLongSide : null,
            interpolation: img.Interpolation.average,
          )
        : oriented;

    final Uint8List encoded;
    try {
      encoded = img.encodeJpg(resized, quality: quality);
    } catch (e) {
      throw ImageCompressionException('画像の圧縮に失敗しました: $e');
    }

    return CompressedImageResult(
      bytes: encoded,
      originalSizeBytes: original.length,
      compressedSizeBytes: encoded.length,
      width: resized.width,
      height: resized.height,
      mimeType: 'image/jpeg',
    );
  }
}
