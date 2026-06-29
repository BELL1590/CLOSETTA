import 'package:image_picker/image_picker.dart';

/// 画像の取得元。
enum ImagePickSource { gallery, camera }

/// image_picker をラップし、ギャラリー選択 / カメラ撮影を抽象化する。
/// 取得後の圧縮・Storage保存は既存フロー（ImageCompressionService →
/// WardrobeImageStorageService）に統一し、ここでは取得元のみを切り替える。
class ImagePickService {
  final ImagePicker _picker;
  ImagePickService([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  /// 取得元から画像を1枚取得する。キャンセル時は null。
  Future<XFile?> pick(ImagePickSource source) {
    return _picker.pickImage(
      source: source == ImagePickSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 85,
    );
  }
}
