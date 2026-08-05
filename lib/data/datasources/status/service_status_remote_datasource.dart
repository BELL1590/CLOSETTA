import 'package:flutter/foundation.dart';

import '../../../config/env.dart';
import '../supabase/supabase_client_provider.dart';

/// Remote ステータス Snapshot の取得結果（Phase OPS-4）。
///
/// - [ServiceStatusUpdated] 新しい Snapshot が届いた（未検証の生データ）
/// - [ServiceStatusNotModified] 端末の版と同じ（本文は届かない）
/// - [ServiceStatusUnavailable] 取得できなかった（呼び出し側は Cache へ）
sealed class ServiceStatusRemoteResult {
  const ServiceStatusRemoteResult();
}

class ServiceStatusUpdated extends ServiceStatusRemoteResult {
  const ServiceStatusUpdated({
    required this.payload,
    required this.snapshotVersion,
    required this.checksum,
  });

  final Map<String, dynamic> payload;
  final int snapshotVersion;
  final String? checksum;
}

class ServiceStatusNotModified extends ServiceStatusRemoteResult {
  const ServiceStatusNotModified();
}

class ServiceStatusUnavailable extends ServiceStatusRemoteResult {
  const ServiceStatusUnavailable();
}

/// 公開ステータスの取得（Edge Function 経由）。
///
/// - 管理テーブルへは触らない。公開 Snapshot を返す Edge Function だけを呼ぶ
/// - 端末が持つ版と同じなら本文は返らない（通信量を抑える）
/// - 失敗しても例外を投げず [ServiceStatusUnavailable] を返す
///   （**アプリ本体を利用不能にしない**・実装指示書 §13）
class ServiceStatusRemoteDataSource {
  const ServiceStatusRemoteDataSource();

  static const String statusFunction = 'get-public-service-status';
  static const Duration timeout = Duration(seconds: 8);

  Future<ServiceStatusRemoteResult> fetchSnapshot({
    required int currentSnapshotVersion,
    String? checksum,
    String? installationId,
  }) async {
    if (Env.useMock) return const ServiceStatusUnavailable();
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke(statusFunction, body: {
        'currentSnapshotVersion': currentSnapshotVersion,
        if (checksum != null) 'checksum': checksum,
        if (installationId != null) 'installationId': installationId,
      }).timeout(timeout);

      final data = res.data;
      if (data is! Map) return const ServiceStatusUnavailable();
      if (data['updated'] != true) return const ServiceStatusNotModified();

      final snapshot = data['snapshot'];
      if (snapshot is! Map) return const ServiceStatusUnavailable();

      final version = data['snapshotVersion'];
      final rawChecksum = data['checksum'];
      return ServiceStatusUpdated(
        payload: Map<String, dynamic>.from(snapshot),
        snapshotVersion: version is num ? version.toInt() : 0,
        checksum: rawChecksum is String && rawChecksum.isNotEmpty
            ? rawChecksum
            : null,
      );
    } catch (e) {
      // 例外の中身は出さない（内部詳細を漏らさない）。
      debugPrint('[status] fetch failed: ${e.runtimeType}');
      return const ServiceStatusUnavailable();
    }
  }
}
