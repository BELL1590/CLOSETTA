import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/data/repositories/purchase_memo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.21：購入予定メモのモデル・買う前チェック・件数取得。
void main() {
  group('PurchaseMemo モデル', () {
    test('fromMap で画像・優先度・商品URL・買う前チェックを読める', () {
      final m = PurchaseMemo.fromMap({
        'id': 'x1',
        'user_id': 'u',
        'item_name': '黒のローファー',
        'status': 'considering',
        'priority': 'high',
        'product_url': 'メモURL',
        'image_storage_path': 'u/x1/original.jpg',
        'thumbnail_storage_path': 'u/x1/thumb.jpg',
        'image_size_bytes': 1234,
        'pre_purchase_check': {'not_duplicate': true, 'within_budget': true},
      });
      expect(m.priority, 'high');
      expect(m.productUrl, 'メモURL');
      expect(m.imageStoragePath, 'u/x1/original.jpg');
      expect(m.hasImage, isTrue);
      expect(m.checkedCount, 2);
    });

    test('カテゴリ・サブカテゴリを fromMap/toInsertMap で往復できる', () {
      final m = PurchaseMemo.fromMap({
        'id': 'c1',
        'user_id': 'u',
        'item_name': '黒のローファー',
        'category': '靴',
        'sub_category': 'ローファー',
      });
      expect(m.category, '靴');
      expect(m.subCategory, 'ローファー');
      expect(m.toInsertMap()['sub_category'], 'ローファー');
    });

    test('画像なしは hasImage=false', () {
      const m = PurchaseMemo(id: 'a', userId: 'u', itemName: 'x');
      expect(m.hasImage, isFalse);
      expect(m.checkedCount, 0);
    });

    test('toInsertMap に新カラムが含まれる', () {
      const m = PurchaseMemo(
        id: 'a',
        userId: 'u',
        itemName: 'x',
        priority: 'mid',
        productUrl: 'url',
        prePurchaseCheck: {'has_scene': true},
        imageStoragePath: 'p/o.jpg',
      );
      final map = m.toInsertMap();
      expect(map['priority'], 'mid');
      expect(map['product_url'], 'url');
      expect(map['pre_purchase_check'], {'has_scene': true});
      expect(map['image_storage_path'], 'p/o.jpg');
    });

    test('clearImageFields で画像情報が消える', () {
      const m = PurchaseMemo(
        id: 'a',
        userId: 'u',
        itemName: 'x',
        imageStoragePath: 'p/o.jpg',
        thumbnailStoragePath: 'p/t.jpg',
      );
      final cleared = m.clearImageFields();
      expect(cleared.hasImage, isFalse);
      expect(cleared.itemName, 'x'); // 他は維持
    });
  });

  group('PrePurchaseCheck', () {
    test('5項目ある', () {
      expect(PrePurchaseCheck.items.length, 5);
      expect(PrePurchaseCheck.totalCount, 5);
    });
    test('判定（4〜5/3/0〜2）', () {
      expect(PrePurchaseCheck.judgment(5), '良い買い物かも');
      expect(PrePurchaseCheck.judgment(4), '良い買い物かも');
      expect(PrePurchaseCheck.judgment(3), '少し考えてもよさそう');
      expect(PrePurchaseCheck.judgment(2), '今回は見送りでもいいかも');
      expect(PrePurchaseCheck.judgment(0), '今回は見送りでもいいかも');
    });
  });

  group('PurchaseMemoRepository（mock・全件数）', () {
    test('countMemos は mock のメモ数と一致し、追加で増える', () async {
      final repo = PurchaseMemoRepository();
      final before = await repo.countMemos();
      expect(before, MockData.instance.memos.length);

      await repo.createMemo(
          const PurchaseMemo(id: '', userId: '', itemName: '追加テスト'));
      final after = await repo.countMemos();
      expect(after, before + 1);
    });
  });
}
