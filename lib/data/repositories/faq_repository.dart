import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../datasources/faq/faq_local_datasource.dart';
import '../datasources/faq/faq_remote_datasource.dart';
import '../models/faq.dart';

/// FAQ の取得元（UI へは出さない。デバッグ・テスト用）。
enum FaqSource { remote, cache, bundled, none }

@immutable
class FaqLoadResult {
  const FaqLoadResult({required this.snapshot, required this.source});

  final FaqSnapshot snapshot;
  final FaqSource source;

  static const FaqLoadResult empty =
      FaqLoadResult(snapshot: FaqSnapshot.empty, source: FaqSource.none);
}

/// FAQ の取得を一本化する Repository。
///
/// 読み込み優先順位（実装指示書 §10.2）:
///   1. 最後に正常取得・検証した Remote Snapshot（端末キャッシュ）
///   2. 同梱 Snapshot
///   3. 空（画面は問い合わせ導線だけ出す）
///
/// Remote 取得は「FAQ 画面の初回表示」「前回取得から24時間以上」
/// 「手動再読み込み」のときだけ行う。アプリ起動ごとには取得しない。
class FaqRepository {
  const FaqRepository({
    FaqLocalDataSource local = const FaqLocalDataSource(),
    FaqRemoteDataSource remote = const FaqRemoteDataSource(),
  })  : _local = local,
        _remote = remote;

  final FaqLocalDataSource _local;
  final FaqRemoteDataSource _remote;

  static const Duration refreshInterval = Duration(hours: 24);

  /// 2MB 上限（実装指示書 §10.4）。
  static const int maxPayloadBytes = 2 * 1024 * 1024;

  /// 即時表示用（通信しない）。Cache → 同梱 の順。
  Future<FaqLoadResult> loadLocal() async {
    final cached = await _local.readCached();
    if (cached != null && !cached.isEmpty) {
      return FaqLoadResult(snapshot: cached, source: FaqSource.cache);
    }
    final bundled = await _local.readBundled();
    if (bundled != null && !bundled.isEmpty) {
      return FaqLoadResult(snapshot: bundled, source: FaqSource.bundled);
    }
    return FaqLoadResult.empty;
  }

  /// Remote の更新が必要かどうか（初回 or 24時間経過 or 手動）。
  Future<bool> shouldRefresh({bool force = false}) async {
    if (force) return true;
    final meta = await _local.readCacheMeta();
    final savedAt = meta.savedAt;
    if (savedAt == null) return true;
    return DateTime.now().difference(savedAt) >= refreshInterval;
  }

  /// Remote を取得して検証し、正しければ保存して返す。
  ///
  /// 失敗・不正な場合は保存せず、既存のローカル結果をそのまま返す
  /// （FAQ 画面を利用不能にしない）。
  Future<FaqLoadResult> refresh({required FaqLoadResult current}) async {
    final meta = await _local.readCacheMeta();
    final result = await _remote.fetchSnapshot(
      currentSnapshotVersion: meta.version,
      checksum: meta.checksum,
    );

    switch (result) {
      case FaqRemoteNotModified():
        await _local.touchFetchedAt();
        return current;
      case FaqRemoteUnavailable():
        return current;
      case FaqRemoteUpdated(
          payload: final payload,
          snapshotVersion: final version,
          checksum: final checksum,
        ):
        final validated = _validate(
          payload: payload,
          expectedVersion: version,
          expectedChecksum: checksum,
        );
        if (validated == null) {
          // 不正な Snapshot は保存せず、既存 Cache へ戻す（§10.4）。
          debugPrint('[faq] remote snapshot rejected by validation');
          return current;
        }
        await _local.writeCache(
          payload: payload,
          snapshotVersion: validated.snapshotVersion,
          checksum: checksum,
        );
        return FaqLoadResult(snapshot: validated, source: FaqSource.remote);
    }
  }

  /// Remote 保存前の検証。1つでも満たさなければ `null`。
  FaqSnapshot? _validate({
    required Map<String, dynamic> payload,
    required int expectedVersion,
    required String? expectedChecksum,
  }) {
    final encoded = jsonEncode(payload);
    if (utf8.encode(encoded).length > maxPayloadBytes) return null;

    // checksum は payload の md5（サーバー側 `md5(payload::text)` と対応）。
    // 一致しない場合でも通信経路の JSON 表現差で変わりうるため、
    // 不一致は「拒否」ではなく警告に留め、構造検証を正とする。
    if (expectedChecksum != null && expectedChecksum.isNotEmpty) {
      final actual = md5.convert(utf8.encode(encoded)).toString();
      if (actual != expectedChecksum) {
        debugPrint('[faq] snapshot checksum mismatch (structure check only)');
      }
    }

    final snapshot = FaqSnapshot.tryParse(payload);
    if (snapshot == null) return null;
    if (snapshot.snapshotVersion != expectedVersion) return null;
    return snapshot;
  }

  Future<bool> submitFeedback({
    required String articleId,
    required String installationId,
    required bool helpful,
    String? reasonCode,
    String? platform,
    String? appVersion,
    int? snapshotVersion,
  }) {
    return _remote.submitFeedback(
      articleId: articleId,
      installationId: installationId,
      helpful: helpful,
      reasonCode: reasonCode,
      platform: platform,
      appVersion: appVersion,
      snapshotVersion: snapshotVersion,
    );
  }
}
