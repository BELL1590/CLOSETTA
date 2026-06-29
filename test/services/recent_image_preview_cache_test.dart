import 'package:closetta/shared/services/recent_image_preview_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.12：登録/更新直後の一時ローカルプレビュー（セッション内）。
void main() {
  test('put / pathFor / remove', () {
    final cache = RecentImagePreviewCache();
    expect(cache.pathFor('a'), isNull);

    cache.put('a', '/tmp/a.jpg');
    expect(cache.pathFor('a'), '/tmp/a.jpg');

    cache.remove('a');
    expect(cache.pathFor('a'), isNull);
  });

  test('空の itemId / path は登録しない', () {
    final cache = RecentImagePreviewCache();
    cache.put('', '/tmp/x.jpg');
    cache.put('id', '');
    expect(cache.pathFor(''), isNull);
    expect(cache.pathFor('id'), isNull);
  });

  test('clear で全消去', () {
    final cache = RecentImagePreviewCache()
      ..put('a', '/tmp/a.jpg')
      ..put('b', '/tmp/b.jpg');
    cache.clear();
    expect(cache.pathFor('a'), isNull);
    expect(cache.pathFor('b'), isNull);
  });
}
