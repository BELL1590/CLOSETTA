import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Hotfix: アイテム編集導線の配線をソース検査で固定する退行防止。
void main() {
  String read(String p) => File(p).readAsStringSync();

  /// フォーマッタの改行揺れに影響されないよう、空白を1つに畳んで比較する。
  String flat(String p) => read(p).replaceAll(RegExp(r'\s+'), ' ');

  test('アイテム詳細の編集ボタンは既存 item を渡して itemForm を開く', () {
    final s = read('lib/features/closet/screens/item_detail_screen.dart');
    expect(
        flat('lib/features/closet/screens/item_detail_screen.dart')
            .contains('context.push(RouteNames.itemForm, extra: item)'),
        true);
    // 削除結果（deleted）で詳細画面も閉じる
    expect(s.contains("result == 'deleted'"), true);
  });

  test('ルーターは extra:WardrobeItem を ItemFormScreen(item:) に渡す', () {
    final r = read('lib/core/router/app_router.dart');
    expect(
        r.contains(
            'if (extra is WardrobeItem) return ItemFormScreen(item: extra);'),
        true);
  });

  test('ItemFormScreen の編集判定は widget.item != null', () {
    final f = read('lib/features/item_form/screens/item_form_screen.dart');
    expect(f.contains('bool get _isEdit => widget.item != null;'), true);
  });

  test('AI入力補助は編集時 mode=edit / itemId=既存id を送る', () {
    final f = read('lib/features/item_form/screens/item_form_screen.dart');
    expect(f.contains('mode: _isEdit'), true);
    expect(f.contains('AiImageTaggingMode.edit'), true);
    expect(f.contains('AiImageTaggingMode.create'), true);
    expect(f.contains('itemId: _isEdit ? widget.item!.id : null'), true);
  });

  test('保存は編集なら update / 新規なら create', () {
    final f = read('lib/features/item_form/screens/item_form_screen.dart');
    expect(f.contains('if (_isEdit) {'), true);
    expect(f.contains('repo.updateItem(itemId, item)'), true);
    expect(f.contains('repo.createItem(item)'), true);
  });
}
