import 'package:closetta/shared/services/image_pick_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

/// ImagePicker を差し替え、取得元の振り分けとキャンセル(null)を検証（§12.1）。
class _FakePicker extends ImagePicker {
  ImageSource? lastSource;
  XFile? toReturn;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    lastSource = source;
    return toReturn;
  }
}

void main() {
  test('gallery 指定で ImageSource.gallery を使う', () async {
    final fake = _FakePicker()..toReturn = XFile('/tmp/a.jpg');
    final service = ImagePickService(fake);

    final result = await service.pick(ImagePickSource.gallery);

    expect(fake.lastSource, ImageSource.gallery);
    expect(result, isNotNull);
  });

  test('camera 指定で ImageSource.camera を使う', () async {
    final fake = _FakePicker()..toReturn = XFile('/tmp/b.jpg');
    final service = ImagePickService(fake);

    final result = await service.pick(ImagePickSource.camera);

    expect(fake.lastSource, ImageSource.camera);
    expect(result, isNotNull);
  });

  test('キャンセル時は null を返す', () async {
    final fake = _FakePicker()..toReturn = null;
    final service = ImagePickService(fake);

    final result = await service.pick(ImagePickSource.camera);

    expect(result, isNull);
  });
}
