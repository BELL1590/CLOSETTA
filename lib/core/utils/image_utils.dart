import 'package:uuid/uuid.dart';

/// 画像まわりのパス・ID ユーティリティ。
///
/// 圧縮・リサイズ・EXIF除去は `ImageCompressionService` が担い、
/// Storage への保存・signed URL生成は `WardrobeImageStorageService` が担う。
class ImageUtils {
  static const _uuid = Uuid();

  /// アップロード前に採番する item_id
  static String newItemId() => _uuid.v4();

  /// Storage 保存パス（original）: wardrobe-images/{user_id}/{item_id}/original.jpg
  static String wardrobeImagePath(String userId, String itemId) =>
      '$userId/$itemId/original.jpg';

  /// Storage 保存パス（thumb）: wardrobe-images/{user_id}/{item_id}/thumb.jpg
  static String wardrobeThumbPath(String userId, String itemId) =>
      '$userId/$itemId/thumb.jpg';

  /// 共有カード保存パス: share-cards/{user_id}/{card_id}.png
  static String shareCardPath(String userId, String cardId) =>
      '$userId/$cardId.png';
}
