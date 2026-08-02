import 'package:closetta/data/models/ai_suggestion.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/domain/services/ai_output_validator.dart';
import 'package:flutter_test/flutter_test.dart';

WardrobeItem _item(String id) =>
    WardrobeItem(id: id, userId: 'u', mainCategory: 'トップス', itemName: '服$id');

AiOutfitResult _result({
  List<AiOutfitItem>? items,
  int score = 80,
  String title = '雨の日のきれいめ通勤コーデ',
  String reason = '白で清潔感があり通勤向け',
}) {
  return AiOutfitResult(
    outfitTitle: title,
    weatherSummary: '今日は雨予報です。',
    items: items ?? [AiOutfitItem(itemId: 'a', role: 'トップス', reason: reason)],
    weatherPoint: '濡れにくい靴を優先しました。',
    styleComment: '落ち着いた配色です。',
    caution: '',
    score: score,
  );
}

void main() {
  final owned = [_item('a'), _item('b')];

  test('正常な出力は valid', () {
    final r = AiOutputValidator.validateOutfit(_result(), owned);
    expect(r.isValid, isTrue);
    expect(r.errors, isEmpty);
  });

  test('登録外 item_id はエラー', () {
    final r = AiOutputValidator.validateOutfit(
      _result(items: [
        const AiOutfitItem(itemId: 'zzz', role: 'トップス', reason: 'x')
      ]),
      owned,
    );
    expect(r.isValid, isFalse);
    expect(r.errors.any((e) => e.contains('登録外')), isTrue);
  });

  test('URL を含むとエラー', () {
    final r = AiOutputValidator.validateOutfit(
      _result(reason: '詳細は https://example.com を参照'),
      owned,
    );
    expect(r.isValid, isFalse);
  });

  test('EC ワードを含むとエラー', () {
    final r = AiOutputValidator.validateOutfit(
      _result(title: '楽天で買えるコーデ'),
      owned,
    );
    expect(r.isValid, isFalse);
  });

  test('score が範囲外はエラー', () {
    final r = AiOutputValidator.validateOutfit(_result(score: 120), owned);
    expect(r.isValid, isFalse);
    expect(r.errors.any((e) => e.contains('score')), isTrue);
  });

  test('items が空はエラー', () {
    final r = AiOutputValidator.validateOutfit(_result(items: []), owned);
    expect(r.isValid, isFalse);
  });

  test('filterOwnedItems は登録外を除外する', () {
    final filtered = AiOutputValidator.filterOwnedItems(
      _result(items: [
        const AiOutfitItem(itemId: 'a', role: 'トップス', reason: 'x'),
        const AiOutfitItem(itemId: 'zzz', role: '靴', reason: 'y'),
      ]),
      owned,
    );
    expect(filtered.items.length, 1);
    expect(filtered.items.first.itemId, 'a');
  });
}
