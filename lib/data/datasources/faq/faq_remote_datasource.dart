import 'package:flutter/foundation.dart';

import '../../../config/env.dart';
import '../supabase/supabase_client_provider.dart';

/// Remote FAQ Snapshot の取得結果。
///
/// - [FaqRemoteUpdated] 新しい Snapshot が届いた（未検証の生データ）
/// - [FaqRemoteNotModified] 端末の版と同じ（本文は届かない）
/// - [FaqRemoteUnavailable] 取得できなかった（呼び出し側は Cache / 同梱へ）
sealed class FaqRemoteResult {
  const FaqRemoteResult();
}

class FaqRemoteUpdated extends FaqRemoteResult {
  const FaqRemoteUpdated({
    required this.payload,
    required this.snapshotVersion,
    required this.checksum,
  });

  final Map<String, dynamic> payload;
  final int snapshotVersion;
  final String? checksum;
}

class FaqRemoteNotModified extends FaqRemoteResult {
  const FaqRemoteNotModified();
}

class FaqRemoteUnavailable extends FaqRemoteResult {
  const FaqRemoteUnavailable();
}

/// Remote FAQ の取得（Edge Function 経由）。
///
/// - 管理テーブルへは触らない。公開 Snapshot を返す Edge Function だけを呼ぶ
/// - 端末が持つ版と同じなら本文は返らない（通信量を抑える）
/// - 失敗しても例外を投げず [FaqRemoteUnavailable] を返す
///   （FAQ 画面を利用不能にしない・実装指示書 §13）
class FaqRemoteDataSource {
  const FaqRemoteDataSource();

  static const String snapshotFunction = 'get-public-faq-snapshot';
  static const String feedbackFunction = 'submit-faq-feedback';
  static const Duration timeout = Duration(seconds: 10);

  Future<FaqRemoteResult> fetchSnapshot({
    required int currentSnapshotVersion,
    String? checksum,
  }) async {
    if (Env.useMock) return const FaqRemoteUnavailable();
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke(snapshotFunction, body: {
        'locale': 'ja',
        'currentSnapshotVersion': currentSnapshotVersion,
        if (checksum != null) 'checksum': checksum,
      }).timeout(timeout);

      final data = res.data;
      if (data is! Map) return const FaqRemoteUnavailable();
      final map = Map<String, dynamic>.from(data);
      if (map['updated'] != true) return const FaqRemoteNotModified();

      final snapshot = map['snapshot'];
      if (snapshot is! Map) return const FaqRemoteUnavailable();
      final version = map['snapshotVersion'];
      return FaqRemoteUpdated(
        payload: Map<String, dynamic>.from(snapshot),
        snapshotVersion: version is num ? version.toInt() : 0,
        checksum: map['checksum'] is String ? map['checksum'] as String : null,
      );
    } catch (e) {
      // 例外の中身は出さない（エラー詳細をユーザーにもログにも残さない）。
      debugPrint('[faq] remote snapshot unavailable: ${e.runtimeType}');
      return const FaqRemoteUnavailable();
    }
  }

  /// FAQ 評価の送信。
  ///
  /// user_id は渡さない（Edge Function が JWT から取り出す）。
  /// 自由記述も個人情報も送らない。
  Future<bool> submitFeedback({
    required String articleId,
    required String installationId,
    required bool helpful,
    String? reasonCode,
    String? platform,
    String? appVersion,
    int? snapshotVersion,
  }) async {
    if (Env.useMock) return true;
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke(feedbackFunction, body: {
        'articleId': articleId,
        'installationId': installationId,
        'helpful': helpful,
        if (!helpful && reasonCode != null) 'reasonCode': reasonCode,
        if (platform != null) 'platform': platform,
        if (appVersion != null) 'appVersion': appVersion,
        if (snapshotVersion != null) 'snapshotVersion': snapshotVersion,
      }).timeout(timeout);
      final data = res.data;
      if (data is! Map) return false;
      return data['success'] == true;
    } catch (e) {
      debugPrint('[faq] feedback failed: ${e.runtimeType}');
      return false;
    }
  }
}
