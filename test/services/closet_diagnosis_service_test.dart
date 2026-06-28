import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/domain/services/closet_diagnosis_service.dart';
import 'package:flutter_test/flutter_test.dart';

WardrobeItem _item(
  String id, {
  required String category,
  String? color,
  int wear = 0,
}) =>
    WardrobeItem(
      id: id,
      userId: 'u',
      itemName: id,
      mainCategory: category,
      color: color,
      wearCount: wear,
    );

void main() {
  final svc = ClosetDiagnosisService();

  test('simple: 件数・小物数・未着用数', () {
    final items = [
      _item('a', category: 'トップス', color: '白', wear: 5),
      _item('b', category: '靴', color: '黒', wear: 0), // 小物・未着用
      _item('c', category: 'バッグ', color: '黒', wear: 2), // 小物
    ];
    final r = svc.simple(items);
    expect(r.itemCount, 3);
    expect(r.accessoryCount, 2); // 靴・バッグ
    expect(r.unwornCount, 1); // b
    expect(r.topColors.first.color, '黒'); // 黒2 > 白1
  });

  test('colorBalance: 多い色・買いすぎ注意（40%以上）', () {
    final items = [
      _item('a', category: 'トップス', color: '黒'),
      _item('b', category: 'ボトムス', color: '黒'),
      _item('c', category: 'アウター', color: '黒'),
      _item('d', category: '靴', color: '白'),
    ];
    final r = svc.colorBalance(items);
    expect(r.manyColors.first.color, '黒');
    // 黒 3/4 = 75% >= 40% → 買いすぎ注意
    expect(r.overspendColor, '黒');
    expect(r.comment, isNotEmpty);
  });

  test('colorBalance: パーソナルカラー断定表現を含まない', () {
    final items = [_item('a', category: 'トップス', color: '白')];
    final r = svc.colorBalance(items);
    for (final ng in ['ブルベ', 'イエベ', '似合いません']) {
      expect(r.comment.contains(ng), isFalse);
    }
  });
}
