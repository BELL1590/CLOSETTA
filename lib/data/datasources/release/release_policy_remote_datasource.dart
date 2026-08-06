import 'package:flutter/foundation.dart';

import '../../../config/env.dart';
import '../../models/release_policy.dart';
import '../supabase/supabase_client_provider.dart';

/// 公開 Release Snapshot の取得結果（Phase OPS-7）。
sealed class ReleasePolicyRemoteResult {
  const ReleasePolicyRemoteResult();
}

class ReleasePolicyUpdated extends ReleasePolicyRemoteResult {
  const ReleasePolicyUpdated({
    required this.payload,
    required this.snapshotVersion,
    required this.checksum,
  });

  final Map<String, dynamic> payload;
  final int snapshotVersion;
  final String? checksum;
}

class ReleasePolicyNotModified extends ReleasePolicyRemoteResult {
  const ReleasePolicyNotModified();
}

class ReleasePolicyUnavailable extends ReleasePolicyRemoteResult {
  const ReleasePolicyUnavailable();
}

/// 公開更新ポリシーの取得（Edge Function 経由）。
///
/// - 管理テーブルへは触らない。公開 Snapshot を返す Function だけを呼ぶ
/// - **User ID / installation ID を送らない**
/// - **Store URL は受け取らない**（Platform 固定設定から解決する）
/// - 端末が持つ版と同じなら本文は返らない（通信量を抑える）
/// - 失敗しても例外を投げず [ReleasePolicyUnavailable] を返す
///   （**アプリ本体を利用不能にしない**・指示書 §12）
class ReleasePolicyRemoteDataSource {
  const ReleasePolicyRemoteDataSource();

  static const String policyFunction = 'get-public-release-policy';
  static const Duration timeout = Duration(seconds: 8);

  Future<ReleasePolicyRemoteResult> fetchSnapshot({
    required AppPlatform? platform,
    required int currentSnapshotVersion,
    String? checksum,
  }) async {
    if (Env.useMock) return const ReleasePolicyUnavailable();
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke(policyFunction, body: {
        if (platform != null) 'platform': platform.key,
        'currentSnapshotVersion': currentSnapshotVersion,
        if (checksum != null) 'checksum': checksum,
      }).timeout(timeout);

      final data = res.data;
      if (data is! Map) return const ReleasePolicyUnavailable();
      if (data['updated'] != true) return const ReleasePolicyNotModified();

      final snapshot = data['snapshot'];
      if (snapshot is! Map) return const ReleasePolicyUnavailable();

      final version = data['snapshotVersion'];
      final rawChecksum = data['checksum'];
      return ReleasePolicyUpdated(
        payload: Map<String, dynamic>.from(snapshot),
        snapshotVersion: version is num ? version.toInt() : 0,
        checksum: rawChecksum is String && rawChecksum.isNotEmpty
            ? rawChecksum
            : null,
      );
    } catch (e) {
      // 例外の中身は出さない（内部詳細を漏らさない）。
      debugPrint('[release] fetch failed: ${e.runtimeType}');
      return const ReleasePolicyUnavailable();
    }
  }
}
