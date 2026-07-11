import 'dart:io';

import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/features/item_form/models/ai_image_tagging_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hotfix: AI入力補助の subCategory がAI応答→候補→保存→再読込まで
/// 欠落しないことを保証する退行防止テスト。
void main() {
  group('AiImageTaggingCandidate の subCategory parse', () {
    test('有効な subCategory を保持する', () {
      final c = AiImageTaggingCandidate.fromMap({
        'candidate': {'category': 'トップス', 'subCategory': 'Tシャツ'},
      });
      expect(c.subCategory, 'Tシャツ');
    });

    test('空文字・空白のみは null に正規化する', () {
      expect(
          AiImageTaggingCandidate.fromMap({
            'candidate': {'category': 'トップス', 'subCategory': ''},
          }).subCategory,
          isNull);
      expect(
          AiImageTaggingCandidate.fromMap({
            'candidate': {'category': 'トップス', 'subCategory': '  '},
          }).subCategory,
          isNull);
    });
  });

  group('taxonomy 検証（subCategoryFor）', () {
    test('category 配下の有効値は保持する', () {
      const c = AiImageTaggingCandidate(
          category: 'トップス', subCategory: 'Tシャツ');
      expect(c.subCategoryFor('トップス'), 'Tシャツ');
    });

    test('不正な組み合わせは null（DB保存させない）', () {
      const c = AiImageTaggingCandidate(category: '靴', subCategory: 'ワイドパンツ');
      expect(c.subCategoryFor('靴'), isNull);
    });

    test('subCategory が null なら null のまま', () {
      const c = AiImageTaggingCandidate(category: 'トップス');
      expect(c.subCategoryFor('トップス'), isNull);
    });
  });

  group('WardrobeItem の sub_category serialization', () {
    const item = WardrobeItem(
      id: 'i1',
      userId: 'u1',
      itemName: '白T',
      mainCategory: 'トップス',
      subCategory: 'Tシャツ',
    );

    test('toInsertMap に sub_category が入る', () {
      expect(item.toInsertMap()['sub_category'], 'Tシャツ');
    });

    test('fromMap で sub_category を読み戻せる（round trip）', () {
      final back = WardrobeItem.fromMap({
        ...item.toInsertMap(),
        'id': 'i1',
        'user_id': 'u1',
      });
      expect(back.subCategory, 'Tシャツ');
    });

    test('copyWithImage / clearImageFields で subCategory を維持する', () {
      expect(item.copyWithImage(imageUrl: 'x').subCategory, 'Tシャツ');
      expect(item.clearImageFields().subCategory, 'Tシャツ');
    });
  });

  group('保存→再読込（mock repository）', () {
    final repo = WardrobeRepository();

    test('createItem 後も subCategory が保持される', () async {
      const item = WardrobeItem(
        id: '',
        userId: 'mock-user',
        itemName: 'テストT',
        mainCategory: 'トップス',
        subCategory: 'Tシャツ',
      );
      await repo.createItem(item);
      final saved = MockData.instance.items
          .firstWhere((i) => i.itemName == 'テストT');
      expect(saved.subCategory, 'Tシャツ');
      MockData.instance.removeItem(saved.id);
    });

    test('updateItem で subCategory を変更・維持できる', () async {
      final target = MockData.instance.items.first;
      final updated = WardrobeItem(
        id: target.id,
        userId: target.userId,
        itemName: target.itemName,
        mainCategory: 'トップス',
        subCategory: 'ブラウス',
      );
      await repo.updateItem(target.id, updated);
      final after =
          MockData.instance.items.firstWhere((i) => i.id == target.id);
      expect(after.subCategory, 'ブラウス');
    });
  });

  group('配線の guardrail（ソース検査）', () {
    String read(String p) => File(p).readAsStringSync();

    test('編集初期値に既存 subCategory を設定している', () {
      final f = read('lib/features/item_form/screens/item_form_screen.dart');
      expect(f.contains('_subCategory = it.subCategory'), true);
    });

    test('候補反映は taxonomy 検証付きで、rejected ログを出す', () {
      final f = read('lib/features/item_form/screens/item_form_screen.dart');
      expect(f.contains('subCategoryFor(c.category)'), true);
      expect(f.contains('subCategory rejected'), true);
      expect(f.contains('[item-form] apply-ai'), true);
    });

    test('保存直前ログ（mode / category / subCategory）がある', () {
      final f = read('lib/features/item_form/screens/item_form_screen.dart');
      expect(f.contains('[item-form] save mode='), true);
    });

    test('Edge: SUB_CATEGORIES 一覧・正規化・rejected ログがある', () {
      final fn = read('supabase/functions/ai-image-tagging/index.ts');
      expect(fn.contains('const SUB_CATEGORIES'), true);
      expect(fn.contains('function normalizeSubCategory'), true);
      expect(fn.contains('normalizeSubCategory(category, ai.subCategory)'), true);
      expect(fn.contains('subCategory rejected'), true);
      // プロンプトで一覧から選ばせる
      expect(fn.contains('categoryに対応する次の一覧から必ず選ぶ'), true);
    });

    test('Edge: taxonomy と同じサブカテゴリ実値を使っている（抜粋）', () {
      final fn = read('supabase/functions/ai-image-tagging/index.ts');
      for (final v in ['Tシャツ', 'ワイドパンツ', 'スニーカー', 'ショルダーバッグ']) {
        // ワイドパンツは taxonomy に無い → Edge にも無いこと
        if (v == 'ワイドパンツ') {
          expect(fn.contains('"$v"'), false, reason: v);
        } else {
          expect(fn.contains('"$v"'), true, reason: v);
        }
      }
    });
  });
}
