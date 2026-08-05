import 'package:flutter/foundation.dart';

import '../datasources/status/service_status_local_datasource.dart';
import '../datasources/status/service_status_remote_datasource.dart';
import '../models/service_status.dart';

/// サービス状況の取得結果。
///
/// [snapshot] が null の場合は「状況を取得できません」と表示する
/// （**「正常」とは断定しない**）。
@immutable
class ServiceStatusResult {
  const ServiceStatusResult({
    required this.snapshot,
    required this.isFromCache,
    required this.fetchedAt,
  });

  final ServiceStatusSnapshot? snapshot;
  final bool isFromCache;
  final DateTime? fetchedAt;

  bool get hasData => snapshot != null;
}

/// サービス状況の Repository（Phase OPS-4 §13）。
///
/// 取得順: Remote → 端末キャッシュ。
/// **同梱のフォールバックは持たない**（古い障害情報を出さないため）。
/// Remote が落ちてもアプリ本体を利用不能にしない。
class ServiceStatusRepository {
  const ServiceStatusRepository({
    ServiceStatusRemoteDataSource remote =
        const ServiceStatusRemoteDataSource(),
    ServiceStatusLocalDataSource local = const ServiceStatusLocalDataSource(),
  })  : _remote = remote,
        _local = local;

  final ServiceStatusRemoteDataSource _remote;
  final ServiceStatusLocalDataSource _local;

  /// Foreground 復帰時の再取得間隔（実装指示書 §13）。
  static const Duration refreshInterval = Duration(minutes: 5);

  /// サービス状況を取得する。
  ///
  /// [force] が false のときは、前回取得から [refreshInterval] 未満なら
  /// キャッシュをそのまま返す（起動のたびに毎回叩かない）。
  Future<ServiceStatusResult> load({
    bool force = false,
    String? installationId,
  }) async {
    final meta = await _local.readCacheMeta();

    if (!force && !shouldRefresh(meta.savedAt)) {
      final cached = await _local.readCached();
      if (cached != null) {
        return ServiceStatusResult(
          snapshot: cached,
          isFromCache: true,
          fetchedAt: meta.savedAt,
        );
      }
    }

    final result = await _remote.fetchSnapshot(
      currentSnapshotVersion: meta.version,
      checksum: meta.checksum,
      installationId: installationId,
    );

    switch (result) {
      case ServiceStatusUpdated(
          :final payload,
          :final snapshotVersion,
          :final checksum
        ):
        // **検証に通ったものだけ**を保存する。
        final parsed = ServiceStatusSnapshot.tryParse(payload);
        if (parsed == null) {
          debugPrint('[status] invalid snapshot rejected');
          return _cachedOrEmpty(meta.savedAt);
        }
        await _local.writeCache(
          payload: payload,
          snapshotVersion:
              snapshotVersion > 0 ? snapshotVersion : parsed.snapshotVersion,
          checksum: checksum,
        );
        return ServiceStatusResult(
          snapshot: parsed,
          isFromCache: false,
          fetchedAt: DateTime.now(),
        );

      case ServiceStatusNotModified():
        await _local.touchFetchedAt();
        final cached = await _local.readCached();
        return ServiceStatusResult(
          snapshot: cached,
          isFromCache: true,
          fetchedAt: DateTime.now(),
        );

      case ServiceStatusUnavailable():
        return _cachedOrEmpty(meta.savedAt);
    }
  }

  Future<ServiceStatusResult> _cachedOrEmpty(DateTime? savedAt) async {
    final cached = await _local.readCached();
    return ServiceStatusResult(
      snapshot: cached,
      isFromCache: true,
      fetchedAt: savedAt,
    );
  }

  /// 前回取得から [refreshInterval] 以上経っているか。
  static bool shouldRefresh(DateTime? lastFetchedAt, {DateTime? now}) {
    if (lastFetchedAt == null) return true;
    final current = now ?? DateTime.now();
    return current.difference(lastFetchedAt) >= refreshInterval;
  }

  /// 表示すべきバナー（閉じた記録を考慮する）。
  ///
  /// 同じ Incident でも `version` が増えていれば **再表示する**。
  Future<ServiceIncident?> resolveBanner(
    ServiceStatusSnapshot? snapshot,
  ) async {
    if (snapshot == null) return null;
    final candidates = snapshot.bannerCandidates;
    if (candidates.isEmpty) return null;

    final dismissed = await _local.readDismissed();
    for (final incident in candidates) {
      // 閉じられない設定のものは常に表示する。
      if (!incident.bannerDismissible) return incident;
      final record = dismissed
          .where((d) => d.incidentPublicId == incident.publicId)
          .firstOrNull;
      if (record == null) return incident;
      if (incident.version > record.incidentVersion) return incident;
    }
    return null;
  }

  /// バナーを閉じる（Incident + Version 単位で記録する）。
  Future<void> dismissBanner(ServiceIncident incident) async {
    if (!incident.bannerDismissible) return;
    await _local.saveDismissed(DismissedBanner(
      incidentPublicId: incident.publicId,
      incidentVersion: incident.version,
      dismissedAt: DateTime.now(),
    ));
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
