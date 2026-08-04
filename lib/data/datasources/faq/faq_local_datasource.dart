import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/faq.dart';

/// FAQ のローカル取得（同梱アセット + 端末キャッシュ）。
///
/// UI から SharedPreferences を直接呼ばない（実装指示書 §10.3）。
/// Snapshot が大きくなった場合に保存先を差し替えられるよう、
/// Repository からはこのクラス経由でのみアクセスする。
class FaqLocalDataSource {
  const FaqLocalDataSource();

  static const String bundledAssetPath = 'assets/faq/faq_snapshot_ja.json';

  static const String _keyPayload = 'faq_snapshot_payload_v1';
  static const String _keyChecksum = 'faq_snapshot_checksum_v1';
  static const String _keyVersion = 'faq_snapshot_version_v1';
  static const String _keySavedAt = 'faq_snapshot_saved_at_v1';

  /// 端末に保存された最後の正常な Remote Snapshot。
  Future<FaqSnapshot?> readCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = prefs.getString(_keyPayload);
      if (payload == null || payload.isEmpty) return null;
      return FaqSnapshot.tryParse(jsonDecode(payload));
    } catch (_) {
      // 壊れたキャッシュは無いものとして扱う（同梱へフォールバックする）。
      return null;
    }
  }

  /// キャッシュのメタ情報（差分取得の条件に使う）。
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

  /// 検証済みの Snapshot だけを保存する（検証は Repository 側で行う）。
  Future<void> writeCache({
    required Map<String, dynamic> payload,
    required int snapshotVersion,
    required String? checksum,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPayload, jsonEncode(payload));
      await prefs.setInt(_keyVersion, snapshotVersion);
      await prefs.setInt(_keySavedAt, DateTime.now().millisecondsSinceEpoch);
      if (checksum == null) {
        await prefs.remove(_keyChecksum);
      } else {
        await prefs.setString(_keyChecksum, checksum);
      }
    } catch (_) {
      // 保存できなくても FAQ の表示は続行する。
    }
  }

  /// 取得時刻だけを更新する（差分なし応答のとき）。
  Future<void> touchFetchedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keySavedAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // 失敗しても致命的ではない。
    }
  }

  /// アプリに同梱した FAQ（オフライン・初回起動・通信失敗時の最終手段）。
  Future<FaqSnapshot?> readBundled() async {
    try {
      final raw = await rootBundle.loadString(bundledAssetPath);
      return FaqSnapshot.tryParse(jsonDecode(raw));
    } catch (e) {
      debugPrint('[faq] bundled snapshot load failed: ${e.runtimeType}');
      return null;
    }
  }
}
