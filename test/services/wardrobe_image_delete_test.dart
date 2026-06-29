import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/shared/services/wardrobe_image_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.10：Storage画像削除・孤児対策。
void main() {
  group('cleanObjectPaths（remove に渡す前の正規化）', () {
    test('null / 空文字を除外する', () {
      final paths = WardrobeImageStorageService.cleanObjectPaths(
          [null, '', '  ', 'u/x/original.jpg']);
      expect(paths, ['u/x/original.jpg']);
    });

    test('重複を排除する', () {
      final paths = WardrobeImageStorageService.cleanObjectPaths(
          ['u/x/a.jpg', 'u/x/a.jpg', 'u/x/b.jpg']);
      expect(paths.length, 2);
      expect(paths.toSet(), {'u/x/a.jpg', 'u/x/b.jpg'});
    });

    test('全て null/空なら空リスト（remove を呼ぶ必要なし）', () {
      final paths =
          WardrobeImageStorageService.cleanObjectPaths([null, '', '   ']);
      expect(paths, isEmpty);
    });
  });

  group('WardrobeItem の画像クリア', () {
    test('clearImageFields は全画像フィールドを null/false にする', () {
      const item = WardrobeItem(
        id: 'x',
        userId: 'u',
        mainCategory: 'トップス',
        imageStoragePath: 'u/x/original.jpg',
        thumbnailStoragePath: 'u/x/thumb.jpg',
        imageUrl: 'https://e/x.jpg',
        imageSizeBytes: 100,
        imageCompressed: true,
      );
      final cleared = item.clearImageFields();
      expect(cleared.imageStoragePath, isNull);
      expect(cleared.thumbnailStoragePath, isNull);
      expect(cleared.imageUrl, isNull);
      expect(cleared.imageSizeBytes, isNull);
      expect(cleared.imageCompressed, isFalse);
      // 画像以外は維持
      expect(cleared.mainCategory, 'トップス');
    });

    test('clearedImageColumns は画像カラムを null/false に更新する Map', () {
      const m = WardrobeItem.clearedImageColumns;
      expect(m['image_storage_path'], isNull);
      expect(m['thumbnail_storage_path'], isNull);
      expect(m['image_compressed'], false);
    });
  });

  group('Repository（mock）削除・画像クリア', () {
    Future<WardrobeItem> seed(WardrobeRepository repo, String name) async {
      await repo.createItem(WardrobeItem(
        id: '',
        userId: '',
        itemName: name,
        mainCategory: 'トップス',
        imageStoragePath: 'u/x/original.jpg',
        thumbnailStoragePath: 'u/x/thumb.jpg',
        imageCompressed: true,
      ));
      final items = await repo.fetchItems();
      return items.firstWhere((i) => i.itemName == name);
    }

    test('removeItemImage で画像カラムが null/false になる', () async {
      final repo = WardrobeRepository();
      final created = await seed(repo, '画像削除対象');

      await repo.removeItemImage(created.id);

      final after = (await repo.fetchItems())
          .firstWhere((i) => i.itemName == '画像削除対象');
      expect(after.imageStoragePath, isNull);
      expect(after.thumbnailStoragePath, isNull);
      expect(after.imageCompressed, isFalse);
    });

    test('deleteItem でアイテムが一覧から消える', () async {
      final repo = WardrobeRepository();
      final created = await seed(repo, 'アイテム削除対象');

      await repo.deleteItem(created.id);

      final items = await repo.fetchItems();
      expect(items.where((i) => i.itemName == 'アイテム削除対象'), isEmpty);
    });

    test('removeItemImage / deleteItem は例外を投げない（mock）', () async {
      final repo = WardrobeRepository();
      // 存在しない id でもクラッシュしない
      await repo.removeItemImage('does-not-exist');
      await repo.deleteItem('does-not-exist');
      expect(MockData.instance.items, isNotEmpty);
    });
  });
}
