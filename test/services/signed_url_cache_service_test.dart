import 'package:closetta/shared/services/signed_url_cache_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.12：signed URL キャッシュ（§14.1）。
void main() {
  final base = DateTime(2026, 1, 1, 12);

  test('同じ storagePath では生成を1回だけ（TTL内はキャッシュ）', () async {
    var calls = 0;
    final svc = SignedUrlCacheService((p) async {
      calls++;
      return 'url:$p';
    });

    expect(await svc.getUrl('a', now: base), 'url:a');
    expect(await svc.getUrl('a', now: base.add(const Duration(hours: 1))),
        'url:a');
    expect(calls, 1);
    expect(svc.isCached('a', now: base.add(const Duration(hours: 1))), isTrue);
  });

  test('TTL 切れなら再生成する', () async {
    var calls = 0;
    final svc = SignedUrlCacheService((p) async {
      calls++;
      return 'url:$p';
    });

    await svc.getUrl('a', now: base);
    // 23時間TTLを超える
    await svc.getUrl('a', now: base.add(const Duration(hours: 24)));
    expect(calls, 2);
  });

  test('invalidate 後は再生成する', () async {
    var calls = 0;
    final svc = SignedUrlCacheService((p) async {
      calls++;
      return 'url:$p';
    });

    await svc.getUrl('a', now: base);
    svc.invalidate('a');
    await svc.getUrl('a', now: base.add(const Duration(minutes: 1)));
    expect(calls, 2);
  });

  test('生成失敗(null)はキャッシュせず、次回再試行できる', () async {
    var calls = 0;
    final svc = SignedUrlCacheService((p) async {
      calls++;
      return null;
    });

    expect(await svc.getUrl('x', now: base), isNull);
    expect(await svc.getUrl('x', now: base), isNull);
    expect(calls, 2);
    expect(svc.isCached('x', now: base), isFalse);
  });
}
