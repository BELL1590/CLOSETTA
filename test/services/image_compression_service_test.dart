import 'dart:io';

import 'package:closetta/shared/services/image_compression_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 純Dart圧縮（package:image）の検証。fixture画像をその場で生成する。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('img_compress_test');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  // 元画像はスマホ写真相当の大きめ JPEG として用意する。
  File makeJpg(String name, int w, int h) {
    final image = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        image.setPixelRgb(x, y, (x * 7) % 256, (y * 13) % 256, (x + y) % 256);
      }
    }
    final f = File('${tmp.path}/$name')
      ..writeAsBytesSync(img.encodeJpg(image, quality: 95));
    return f;
  }

  test('compressForWardrobeUpload は JPEG を生成し長辺を縮小する', () async {
    const service = ImageImageCompressionService();
    final src = makeJpg('big.jpg', 3000, 2000); // 長辺3000

    final result =
        await service.compressForWardrobeUpload(file: src, maxLongSide: 1600);

    expect(result.bytes, isNotEmpty);
    expect(result.mimeType, 'image/jpeg');
    // 長辺は maxLongSide 以内
    expect(result.width, 1600);
    expect(result.height, lessThanOrEqualTo(1600));
    // 長辺縮小により元画像より小さくなる
    expect(result.compressedSizeBytes, lessThan(result.originalSizeBytes));
  });

  test('createThumbnail は小さいサムネイルを生成する', () async {
    const service = ImageImageCompressionService();
    final src = makeJpg('thumb_src.jpg', 1200, 1200);

    final thumb = await service.createThumbnail(file: src, maxLongSide: 500);

    expect(thumb, isNotNull);
    expect(thumb!.width, lessThanOrEqualTo(500));
    expect(thumb.height, lessThanOrEqualTo(500));
  });

  test('壊れた画像は ImageCompressionException を投げる', () async {
    const service = ImageImageCompressionService();
    final broken = File('${tmp.path}/broken.jpg')
      ..writeAsBytesSync([0, 1, 2, 3, 4]); // 画像として不正

    expect(
      () => service.compressForWardrobeUpload(file: broken),
      throwsA(isA<ImageCompressionException>()),
    );
  });

  test('空ファイルは ImageCompressionException を投げる', () async {
    const service = ImageImageCompressionService();
    final empty = File('${tmp.path}/empty.jpg')..writeAsBytesSync([]);

    expect(
      () => service.compressForWardrobeUpload(file: empty),
      throwsA(isA<ImageCompressionException>()),
    );
  });
}
