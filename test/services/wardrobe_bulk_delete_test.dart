import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.13：一括削除（§13.2）。mockモードでのDB側挙動を検証。
void main() {
  test('空リストは何もしない（requested/deleted=0）', () async {
    final repo = WardrobeRepository();
    final r = await repo.bulkDeleteItems([]);
    expect(r.requestedCount, 0);
    expect(r.deletedCount, 0);
    expect(r.storageCleanupHadError, isFalse);
  });

  test('bulkDeleteItems で対象が一覧から消える（mock）', () async {
    final repo = WardrobeRepository();
    await repo.createItem(const WardrobeItem(
        id: '', userId: '', itemName: 'BulkA', mainCategory: 'トップス'));
    await repo.createItem(const WardrobeItem(
        id: '', userId: '', itemName: 'BulkB', mainCategory: 'トップス'));

    final seeded = await repo.fetchItems();
    final ids = seeded
        .where((i) => i.itemName == 'BulkA' || i.itemName == 'BulkB')
        .map((e) => e.id)
        .toList();
    expect(ids.length, 2);

    final result = await repo.bulkDeleteItems(ids);
    expect(result.deletedCount, 2);

    final after = await repo.fetchItems();
    expect(
        after.where((i) => i.itemName == 'BulkA' || i.itemName == 'BulkB'),
        isEmpty);
  });

  test('重複/空 id は除外される', () async {
    final repo = WardrobeRepository();
    await repo.createItem(const WardrobeItem(
        id: '', userId: '', itemName: 'BulkDup', mainCategory: 'トップス'));
    final created = (await repo.fetchItems())
        .firstWhere((i) => i.itemName == 'BulkDup');

    final result =
        await repo.bulkDeleteItems([created.id, created.id, '']);
    expect(result.requestedCount, 1); // 重複と空は除外
  });
}
