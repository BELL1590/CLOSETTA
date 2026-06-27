import 'dart:io';
import 'package:uuid/uuid.dart';

/// 画像まわりのユーティリティ
///
/// v1初期は圧縮・EXIF削除を未実装のスタブとし、後フェーズで
/// flutter_image_compress 等で実装する（TODO）。
/// image_picker の maxWidth / imageQuality で簡易リサイズは適用済み。
class ImageUtils {
  static const _uuid = Uuid();

  /// アップロード前に採番する item_id
  static String newItemId() => _uuid.v4();

  /// Storage 保存パス: wardrobe-images/{user_id}/{item_id}.jpg
  static String wardrobeImagePath(String userId, String itemId) =>
      '$userId/$itemId.jpg';

  /// 共有カード保存パス: share-cards/{user_id}/{card_id}.png
  static String shareCardPath(String userId, String cardId) =>
      '$userId/$cardId.png';

  /// 画像を圧縮する（v1はそのまま返す）。
  /// TODO(phase4): flutter_image_compress で JPEG/WebP へ圧縮しサイズ削減。
  static Future<File> compress(File file) async {
    // TODO: 圧縮実装（品質85・長辺1280目安）
    return file;
  }

  /// EXIF の位置情報を削除する（v1はそのまま返す）。
  /// プライバシー保護のため本番では必須。
  /// TODO(phase4): EXIF GPS タグの除去を実装。
  static Future<File> stripExif(File file) async {
    // TODO: EXIF 位置情報の削除実装
    return file;
  }

  /// 圧縮 + EXIF除去をまとめて適用（v1はパススルー）。
  static Future<File> prepareForUpload(File file) async {
    final compressed = await compress(file);
    return stripExif(compressed);
  }
}
