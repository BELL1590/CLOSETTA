// 管理者一斉配信のモデル群（Phase PROD-4 拡張）。

/// dryRun の配信対象プレビュー。
class AdminBroadcastPreview {
  final int targetUserCount;
  final int targetDeviceCount;
  final int skippedCount;
  const AdminBroadcastPreview({
    required this.targetUserCount,
    required this.targetDeviceCount,
    required this.skippedCount,
  });

  factory AdminBroadcastPreview.fromMap(Map<String, dynamic> map) {
    return AdminBroadcastPreview(
      targetUserCount: (map['targetUserCount'] as num?)?.toInt() ?? 0,
      targetDeviceCount: (map['targetDeviceCount'] as num?)?.toInt() ?? 0,
      skippedCount: (map['skippedCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 配信キュー投入結果（202 Accepted）。
class AdminBroadcastResult {
  final String broadcastId;
  final int targetUserCount;
  final int targetDeviceCount;
  final bool duplicate;
  const AdminBroadcastResult({
    required this.broadcastId,
    required this.targetUserCount,
    required this.targetDeviceCount,
    this.duplicate = false,
  });

  factory AdminBroadcastResult.fromMap(Map<String, dynamic> map) {
    return AdminBroadcastResult(
      broadcastId: (map['broadcastId'] as String?) ?? '',
      targetUserCount: (map['targetUserCount'] as num?)?.toInt() ?? 0,
      targetDeviceCount: (map['targetDeviceCount'] as num?)?.toInt() ?? 0,
      duplicate: (map['duplicate'] as bool?) ?? false,
    );
  }
}

/// 配信履歴の1件（個人情報・token は含めない）。
class AdminBroadcastHistoryItem {
  final String id;
  final String title;
  final String status;
  final int targetCount;
  final int sentCount;
  final int failedCount;
  final int skippedCount;
  final DateTime createdAt;

  const AdminBroadcastHistoryItem({
    required this.id,
    required this.title,
    required this.status,
    required this.targetCount,
    required this.sentCount,
    required this.failedCount,
    required this.skippedCount,
    required this.createdAt,
  });

  factory AdminBroadcastHistoryItem.fromMap(Map<String, dynamic> map) {
    return AdminBroadcastHistoryItem(
      id: (map['id'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'queued',
      targetCount: (map['target_count'] as num?)?.toInt() ?? 0,
      sentCount: (map['sent_count'] as num?)?.toInt() ?? 0,
      failedCount: (map['failed_count'] as num?)?.toInt() ?? 0,
      skippedCount: (map['skipped_count'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '')?.toLocal() ??
              DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  String get statusLabel => switch (status) {
        'queued' => 'キュー投入',
        'processing' => '配信中',
        'completed' => '完了',
        'partially_failed' => '一部失敗',
        'failed' => '失敗',
        'cancelled' => 'キャンセル',
        _ => status,
      };
}
