import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/service_status.dart';

/// サービス状況の端末保存（Phase OPS-4 §13）。
///
/// UI から SharedPreferences を直接呼ばない（必ずこのクラス経由）。
/// - 最後の正常な Snapshot をキャッシュする
/// - 閉じた告知（Incident 単位・Version 付き）を保存する
class ServiceStatusLocalDataSource {
  const ServiceStatusLocalDataSource();

  static const String _keyPayload = 'service_status_payload_v1';
  static const String _keyChecksum = 'service_status_checksum_v1';
  static const String _keyVersion = 'service_status_version_v1';
  static const String _keySavedAt = 'service_status_saved_at_v1';
  static const String _keyDismissed = 'service_status_dismissed_v1';

  /// 閉じた告知の保存上限（増えすぎないように古いものから捨てる）。
  static const int maxDismissedEntries = 50;

  /// 端末に保存された最後の正常な Snapshot。
  Future<ServiceStatusSnapshot?> readCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = prefs.getString(_keyPayload);
      if (payload == null || payload.isEmpty) return null;
      return ServiceStatusSnapshot.tryParse(jsonDecode(payload));
    } catch (_) {
      // 壊れたキャッシュは無いものとして扱う。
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

  /// 検証済みの Snapshot だけを保存する。
  ///
  /// **不正な Snapshot はここへ渡さない**（Repository が検証してから呼ぶ）。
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
      debugPrint('[status] cache write failed: ${e.runtimeType}');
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
  // 閉じた告知
  // ----------------------------------------------------------

  Future<List<DismissedBanner>> readDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyDismissed);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <DismissedBanner>[];
      for (final item in decoded) {
        final entry = DismissedBanner.tryParse(item);
        if (entry != null) entries.add(entry);
      }
      return entries;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveDismissed(DismissedBanner entry) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = await readDismissed();
      final next = <DismissedBanner>[
        entry,
        ...existing.where((e) => e.incidentPublicId != entry.incidentPublicId),
      ].take(maxDismissedEntries).toList();
      await prefs.setString(
        _keyDismissed,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[status] dismiss save failed: ${e.runtimeType}');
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
    } catch (_) {
      // 失敗しても致命的ではない。
    }
  }
}
