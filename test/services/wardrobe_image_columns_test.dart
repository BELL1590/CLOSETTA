import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// 画像カラム（image_storage_path 等）の保存・往復を検証（§19.3）。
void main() {
  test('toInsertMap は画像カラムを含む（設定時）', () {
    const item = WardrobeItem(
      id: 'x',
      userId: 'u',
      mainCategory: 'トップス',
      imageStoragePath: 'u/x/original.jpg',
      thumbnailStoragePath: 'u/x/thumb.jpg',
      imageSizeBytes: 12345,
      originalImageSizeBytes: 67890,
      imageWidth: 1600,
      imageHeight: 1200,
      imageMimeType: 'image/jpeg',
      imageCompressed: true,
    );

    final map = item.toInsertMap();
    expect(map['image_storage_path'], 'u/x/original.jpg');
    expect(map['thumbnail_storage_path'], 'u/x/thumb.jpg');
    expect(map['image_size_bytes'], 12345);
    expect(map['original_image_size_bytes'], 67890);
    expect(map['image_width'], 1600);
    expect(map['image_height'], 1200);
    expect(map['image_mime_type'], 'image/jpeg');
    expect(map['image_compressed'], true);
  });

  test('画像なしアイテムは image_storage_path が null / 未圧縮', () {
    const item =
        WardrobeItem(id: 'y', userId: 'u', mainCategory: 'バッグ');
    final map = item.toInsertMap();
    expect(map['image_storage_path'], isNull);
    expect(map['thumbnail_storage_path'], isNull);
    expect(map['image_compressed'], false);
  });

  test('fromMap は画像カラムを読み取る', () {
    final item = WardrobeItem.fromMap({
      'id': 'z',
      'user_id': 'u',
      'main_category': '靴',
      'image_storage_path': 'u/z/original.jpg',
      'image_compressed': true,
      'image_size_bytes': 200000,
      'original_image_size_bytes': 4000000,
    });
    expect(item.imageStoragePath, 'u/z/original.jpg');
    expect(item.imageCompressed, isTrue);
    expect(item.imageSizeBytes, 200000);
    expect(item.originalImageSizeBytes, 4000000);
  });

  group('mock createItem 往復', () {
    test('画像付きで登録すると一覧/詳細に image_storage_path が残る', () async {
      final repo = WardrobeRepository();
      const item = WardrobeItem(
        id: 'newid',
        userId: '',
        itemName: '白シャツ',
        mainCategory: 'トップス',
        imageStoragePath: 'u/newid/original.jpg',
        thumbnailStoragePath: 'u/newid/thumb.jpg',
        imageCompressed: true,
        imageSizeBytes: 300000,
        originalImageSizeBytes: 5000000,
      );
      await repo.createItem(item);

      final items = await repo.fetchItems();
      final saved = items.firstWhere((i) => i.itemName == '白シャツ');
      expect(saved.imageStoragePath, 'u/newid/original.jpg');
      expect(saved.thumbnailStoragePath, 'u/newid/thumb.jpg');
      expect(saved.imageCompressed, isTrue);
    });

    test('画像なしで登録すると image_storage_path は null', () async {
      final repo = WardrobeRepository();
      const item = WardrobeItem(
        id: 'noimg',
        userId: '',
        itemName: '画像なし帽子',
        mainCategory: '小物',
      );
      await repo.createItem(item);

      final items = await repo.fetchItems();
      final saved = items.firstWhere((i) => i.itemName == '画像なし帽子');
      expect(saved.imageStoragePath, isNull);
      expect(saved.imageCompressed, isFalse);
    });
  });
}
