import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// インストール単位の識別子（Phase PROD-4 §9）。
///
/// - 広告ID・ハードウェアIDは使わない（ランダム UUID のみ）
/// - アプリ専用ローカル保存（SharedPreferences）。秘密情報ではなく、
///   Token 更新・logout 時解除・複数端末識別のためのキーとして使う
/// - 再インストールで変わってよい
class InstallationIdStore {
  const InstallationIdStore();

  static const String _key = 'push_installation_id_v1';
  static String? _memoryCache;

  /// 保存済み ID を返す。無ければ生成して保存する。
  Future<String> getOrCreate() async {
    final cached = _memoryCache;
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString(_key);
      if (existing != null && existing.isNotEmpty) {
        _memoryCache = existing;
        return existing;
      }
      final id = const Uuid().v4();
      await prefs.setString(_key, id);
      _memoryCache = id;
      return id;
    } catch (_) {
      // 保存失敗時はセッション内のみ有効なIDで続行（次回起動で再生成）。
      final id = _memoryCache ?? const Uuid().v4();
      _memoryCache = id;
      return id;
    }
  }
}
