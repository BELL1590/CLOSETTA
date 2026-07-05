/// AIプロバイダー状態（Phase 5.31.3）。ai-provider-health の出力に対応。
/// 欠損キーでも落ちないことを優先する。APIキーの実値は含まれない。
class AiProviderStatus {
  final String provider; // gemini
  final String mode; // gemini / mock
  final bool configured;
  final bool apiKeyConfigured;
  final String model;
  final String apiVersion;
  final bool modelFound;
  final bool supportsGenerateContent;
  final bool smokeTestRequested;

  /// null=未実行 / true=成功 / false=失敗
  final bool? smokeTestOk;
  final String status; // available / unavailable / not_configured
  final String? reason;
  final String checkedAt;

  const AiProviderStatus({
    this.provider = 'gemini',
    this.mode = 'mock',
    this.configured = false,
    this.apiKeyConfigured = false,
    this.model = '',
    this.apiVersion = '',
    this.modelFound = false,
    this.supportsGenerateContent = false,
    this.smokeTestRequested = false,
    this.smokeTestOk,
    this.status = 'not_configured',
    this.reason,
    this.checkedAt = '',
  });

  factory AiProviderStatus.fromMap(Map<String, dynamic> map) {
    return AiProviderStatus(
      provider: (map['provider'] ?? 'gemini').toString(),
      mode: (map['mode'] ?? 'mock').toString(),
      configured: map['configured'] == true,
      apiKeyConfigured: map['apiKeyConfigured'] == true,
      model: (map['model'] ?? '').toString(),
      apiVersion: (map['apiVersion'] ?? '').toString(),
      modelFound: map['modelFound'] == true,
      supportsGenerateContent: map['supportsGenerateContent'] == true,
      smokeTestRequested: map['smokeTestRequested'] == true,
      smokeTestOk:
          (map['smokeTestOk'] is bool) ? map['smokeTestOk'] as bool : null,
      status: (map['status'] ?? 'not_configured').toString(),
      reason: map['reason']?.toString(),
      checkedAt: (map['checkedAt'] ?? '').toString(),
    );
  }
}
