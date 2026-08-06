import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/release_policy.dart';

/// 更新ポリシーの端末保存（Phase OPS-7 §12 / §14）。
///
/// UI から SharedPreferences を直接呼ばない（必ずこのクラス経由）。
/// - 最後の **検証済み** Snapshot をキャッシュする（不正 Snapshot は保存しない）
/// - 閉じた recommended バナーを Policy Version 単位で保存する
/// - 「新機能」を見せた Release の Build Number を保存する
class ReleasePolicyLocalDataSource {
  const ReleasePolicyLocalDataSource();

  static const String _keyPayload = 'release_policy_payload_v1';
  static const String _keyChecksum = 'release_policy_checksum_v1';
  static const String _keyVersion = 'release_policy_version_v1';
  static const String _keySavedAt = 'release_policy_saved_at_v1';
  static const String _keyDismissed = 'release_policy_dismissed_v1';
  static const String _keyLastSeenRelease = 'last_seen_release_build_v1';

  /// 閉じた案内の保存上限（増えすぎないように古いものから捨てる）。
  static const int maxDismissedEntries = 20;

  /// 端末に保存された最後の検証済み Snapshot。
  Future<ReleaseSnapshot?> readCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = prefs.getString(_keyPayload);
      if (payload == null || payload.isEmpty) return null;
      return ReleaseSnapshot.tryParse(jsonDecode(payload));
    } catch (_) {
      // 壊れたキャッシュは無いものとして扱う（Fail-open）。
      return null;
    }
  }

  /// キャッシュのメタ情報（差分取得と鮮度判定に使う）。
  Future<({int version, String? checksum, DateTime? savedAt})>
      readCacheMeta() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedAtMs = prefs.getInt(_keySavedAt);
      return (
        version: prefs.getInt(_keyVersion) ?? 0,
        checksum: prefs.getString(_keyChecksum),
        savedAt: savedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(savedAtMs),
      );
    } catch (_) {
      return (version: 0, checksum: null, savedAt: null);
    }
  }

  /// **検証済みの Snapshot だけ**を保存する。
  ///
  /// 不正な Snapshot はここへ渡さない（Repository が検証してから呼ぶ）。
  Future<void> writeCache({
    required Map<String, dynamic> payload,
    required int snapshotVersion,
    String? checksum,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPayload, jsonEncode(payload));
      await prefs.setInt(_keyVersion, snapshotVersion);
      await prefs.setInt(_keySavedAt, DateTime.now().millisecondsSinceEpoch);
      if (checksum != null) {
        await prefs.setString(_keyChecksum, checksum);
      } else {
        await prefs.remove(_keyChecksum);
      }
    } catch (e) {
      // 保存失敗は致命的ではない（次回に再取得する）。
      debugPrint('[release] cache write failed: ${e.runtimeType}');
    }
  }

  /// 取得時刻だけを更新する（本文が変わっていないとき）。
  Future<void> touchFetchedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keySavedAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // 失敗しても次回に再取得するだけ。
    }
  }

  // ----------------------------------------------------------
  // 閉じた recommended 案内（Policy Version 単位）
  // ----------------------------------------------------------

  Future<Set<String>> readDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_keyDismissed);
      return raw == null ? <String>{} : raw.toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> saveDismissed(String dismissKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getStringList(_keyDismissed) ?? const <String>[];
      final next = <String>[
        dismissKey,
        ...existing.where((e) => e != dismissKey),
      ].take(maxDismissedEntries).toList();
      await prefs.setStringList(_keyDismissed, next);
    } catch (e) {
      debugPrint('[release] dismiss save failed: ${e.runtimeType}');
    }
  }

  // ----------------------------------------------------------
  // 「新機能」を見せた Release（§14）
  // ----------------------------------------------------------

  Future<int?> readLastSeenReleaseBuild() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_keyLastSeenRelease);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastSeenReleaseBuild(int buildNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyLastSeenRelease, buildNumber);
    } catch (e) {
      debugPrint('[release] last seen save failed: ${e.runtimeType}');
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyPayload);
      await prefs.remove(_keyChecksum);
      await prefs.remove(_keyVersion);
      await prefs.remove(_keySavedAt);
      await prefs.remove(_keyDismissed);
      await prefs.remove(_keyLastSeenRelease);
    } catch (_) {
      // 失敗しても致命的ではない。
    }
  }
}
