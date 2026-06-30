import 'package:closetta/shared/data/wardrobe_taxonomy.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.19：サブカテゴリ選択式マスタ。
void main() {
  test('主要な大カテゴリが含まれる', () {
    final labels = WardrobeTaxonomy.categoryLabels;
    for (final c in ['トップス', 'ボトムス', 'ワンピース', 'アウター', '靴', 'バッグ', '小物']) {
      expect(labels, contains(c), reason: '$c が大カテゴリにない');
    }
  });

  test('トップスのサブカテゴリ候補に Tシャツ が含まれる', () {
    final subs = WardrobeTaxonomy.subcategoryValuesOf('トップス');
    expect(subs, contains('Tシャツ'));
    expect(subs, contains('シャツ'));
    expect(subs, contains('その他トップス'));
  });

  test('靴のサブカテゴリ候補に スニーカー が含まれる', () {
    expect(WardrobeTaxonomy.subcategoryValuesOf('靴'), contains('スニーカー'));
  });

  test('未知カテゴリのサブカテゴリは空（クラッシュしない）', () {
    expect(WardrobeTaxonomy.subcategoriesOf('存在しないカテゴリ'), isEmpty);
    expect(WardrobeTaxonomy.subcategoriesOf(null), isEmpty);
  });

  test('isKnownSubcategory が正しく判定する', () {
    expect(WardrobeTaxonomy.isKnownSubcategory('トップス', 'Tシャツ'), isTrue);
    // 別カテゴリのサブカテゴリは false
    expect(WardrobeTaxonomy.isKnownSubcategory('靴', 'Tシャツ'), isFalse);
    // 未設定・未知値は false
    expect(WardrobeTaxonomy.isKnownSubcategory('トップス', null), isFalse);
    expect(WardrobeTaxonomy.isKnownSubcategory('トップス', '謎サブ'), isFalse);
  });

  test('displaySubcategory：未設定は「未設定」、未知値はそのまま', () {
    expect(WardrobeTaxonomy.displaySubcategory('トップス', null), '未設定');
    expect(WardrobeTaxonomy.displaySubcategory('トップス', ''), '未設定');
    expect(WardrobeTaxonomy.displaySubcategory('トップス', 'Tシャツ'), 'Tシャツ');
    expect(WardrobeTaxonomy.displaySubcategory('トップス', '謎サブ'), '謎サブ');
  });

  test('subcategoryMap は全カテゴリ分を持つ', () {
    final map = WardrobeTaxonomy.subcategoryMap;
    expect(map.keys, containsAll(WardrobeTaxonomy.categoryValues));
    expect(map['トップス'], contains('ニット'));
  });
}
