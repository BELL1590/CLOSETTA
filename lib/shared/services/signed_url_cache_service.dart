/// キャッシュ済み signed URL（URL文字列 + アプリ内有効期限）。
class CachedSignedUrl {
  final String url;
  final DateTime expiresAt;
  const CachedSignedUrl(this.url, this.expiresAt);
}

/// signed URL を storagePath 単位でキャッシュする。
/// - 同じ path は TTL 内ならキャッシュを返し、生成（createSignedUrl）を再実行しない
/// - 同時要求は in-flight Future を共有して二重生成を防ぐ
/// - 生成失敗（null）はキャッシュせず、placeholder にフォールバックできる
/// - 画像削除/変更/再upload 時は invalidate で該当 path を破棄する
class SignedUrlCacheService {
  final Future<String?> Function(String storagePath) _generate;
  final Duration ttl;
  final Map<String, CachedSignedUrl> _cache = {};
  final Map<String, Future<String?>> _inflight = {};

  SignedUrlCacheService(this._generate,
      {this.ttl = const Duration(hours: 23)});

  Future<String?> getUrl(String storagePath, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final cached = _cache[storagePath];
    if (cached != null && cached.expiresAt.isAfter(at)) {
      return Future.value(cached.url);
    }
    final inflight = _inflight[storagePath];
    if (inflight != null) return inflight;

    final future = _run(storagePath, at);
    _inflight[storagePath] = future;
    return future;
  }

  Future<String?> _run(String storagePath, DateTime at) async {
    try {
      final url = await _generate(storagePath);
      if (url != null && url.isNotEmpty) {
        _cache[storagePath] = CachedSignedUrl(url, at.add(ttl));
      }
      return url;
    } finally {
      _inflight.remove(storagePath);
    }
  }

  /// 該当 path のキャッシュを破棄（次回 getUrl で再生成）。
  void invalidate(String storagePath) {
    _cache.remove(storagePath);
    _inflight.remove(storagePath);
  }

  void clear() {
    _cache.clear();
    _inflight.clear();
  }

  /// テスト用：キャッシュ済みか。
  bool isCached(String storagePath, {DateTime? now}) {
    final c = _cache[storagePath];
    return c != null && c.expiresAt.isAfter(now ?? DateTime.now());
  }
}
