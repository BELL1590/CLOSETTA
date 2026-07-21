/// 管理者テストPush 送信結果（Phase PROD-4 仕上げ）。
class AdminTestPushResult {
  final bool success;
  final int targetCount;
  final int sentCount;
  final int failedCount;

  const AdminTestPushResult({
    required this.success,
    required this.targetCount,
    required this.sentCount,
    required this.failedCount,
  });

  factory AdminTestPushResult.fromMap(Map<String, dynamic> map) {
    return AdminTestPushResult(
      success: (map['success'] as bool?) ?? false,
      targetCount: (map['targetCount'] as num?)?.toInt() ?? 0,
      sentCount: (map['sentCount'] as num?)?.toInt() ?? 0,
      failedCount: (map['failedCount'] as num?)?.toInt() ?? 0,
    );
  }
}
