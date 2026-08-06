import 'package:flutter/foundation.dart';

/// 更新ポリシーのモデル（Phase OPS-7）。
///
/// アプリは公開 Snapshot（Edge Function 経由）だけを扱う。
/// Internal Summary / Checklist / 管理者 ID / Commit / Store Reference は
/// サーバーが返さないが、**万一含まれていても取り込まない**ように
/// ここで allowlist 検証する。
///
/// **Store URL は Snapshot から受け取らない。**
/// ストアを開く URL は Platform 固定設定（`StoreLinks`）から解決する。

/// 更新案内の強さ。
enum UpdatePolicyMode {
  none('none'),
  recommended('recommended'),
  required('required');

  const UpdatePolicyMode(this.key);

  final String key;

  static UpdatePolicyMode fromKey(String? key) {
    for (final value in UpdatePolicyMode.values) {
      if (value.key == key) return value;
    }
    return UpdatePolicyMode.none;
  }
}

/// 対象プラットフォーム。
enum AppPlatform {
  android('android'),
  ios('ios');

  const AppPlatform(this.key);

  final String key;

  static AppPlatform? tryFromKey(String? key) {
    for (final value in AppPlatform.values) {
      if (value.key == key) return value;
    }
    return null;
  }
}

/// インストール済みアプリの情報。
///
/// **`AppConstants.appVersion` は更新判定の正本にしない。**
/// 判定は [buildNumber]（整数）で行い、Version 文字列の辞書順比較はしない。
@immutable
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.versionName,
    required this.buildNumber,
    required this.platform,
  });

  final String versionName;

  /// インストール済みアプリの Build Number。
  /// 取得できなかった場合は `null`（**強制更新しない**）。
  final int? buildNumber;

  /// 実行中のプラットフォーム。判定できないときは `null`。
  final AppPlatform? platform;

  bool get isUsable => buildNumber != null && buildNumber! >= 1;
}

/// 公開 Snapshot 内の 1 プラットフォーム分の更新ポリシー。
@immutable
class UpdatePolicy {
  const UpdatePolicy({
    required this.policyId,
    required this.platform,
    required this.mode,
    required this.title,
    required this.message,
    required this.policyVersion,
    this.minimumBuildNumber,
    this.minimumVersionName,
    this.recommendedBuildNumber,
    this.recommendedVersionName,
    this.effectiveAt,
    this.graceUntil,
    this.expiresAt,
  });

  final String policyId;
  final AppPlatform platform;
  final UpdatePolicyMode mode;
  final String title;
  final String message;
  final int policyVersion;
  final int? minimumBuildNumber;
  final String? minimumVersionName;
  final int? recommendedBuildNumber;
  final String? recommendedVersionName;
  final DateTime? effectiveAt;
  final DateTime? graceUntil;
  final DateTime? expiresAt;

  /// Dismiss を Policy Version 単位で覚えるためのキー。
  String get dismissKey => '$policyId#$policyVersion';

  /// 必須更新として扱える最低条件を満たしているか。
  ///
  /// **Build Number / effective_at / grace_until が揃っていない
  /// Policy を required として適用しない。**
  bool get isRequiredWellFormed =>
      mode == UpdatePolicyMode.required &&
      minimumBuildNumber != null &&
      minimumBuildNumber! >= 1 &&
      effectiveAt != null &&
      graceUntil != null;

  static UpdatePolicy? tryParse(String platformKey, Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final platform = AppPlatform.tryFromKey(platformKey);
    if (platform == null) return null;

    final policyId = _asString(map['policyId']);
    final title = _asString(map['title']);
    final message = _asString(map['message']);
    if (policyId == null || title == null || message == null) return null;
    // HTML・外部 URL を含む文面は取り込まない（サーバーでも拒否している）。
    if (_looksUnsafe(title) || _looksUnsafe(message)) return null;

    return UpdatePolicy(
      policyId: policyId,
      platform: platform,
      mode: UpdatePolicyMode.fromKey(_asString(map['mode'])),
      title: title,
      message: message,
      policyVersion: _asInt(map['policyVersion']) ?? 1,
      minimumBuildNumber: _asInt(map['minimumBuildNumber']),
      minimumVersionName: _asString(map['minimumVersionName']),
      recommendedBuildNumber: _asInt(map['recommendedBuildNumber']),
      recommendedVersionName: _asString(map['recommendedVersionName']),
      effectiveAt: _asDate(map['effectiveAt']),
      graceUntil: _asDate(map['graceUntil']),
      expiresAt: _asDate(map['expiresAt']),
    );
  }
}

/// 公開済み Release（新機能画面で見せる情報だけ）。
@immutable
class PublicRelease {
  const PublicRelease({
    required this.platform,
    required this.versionName,
    required this.buildNumber,
    this.releasedAt,
    this.releaseNotes,
  });

  final AppPlatform platform;
  final String versionName;
  final int buildNumber;
  final DateTime? releasedAt;
  final String? releaseNotes;

  static PublicRelease? tryParse(Object? raw, {String? platformKey}) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final platform =
        AppPlatform.tryFromKey(platformKey ?? _asString(map['platform']));
    if (platform == null) return null;

    final versionName = _asString(map['versionName']);
    final buildNumber = _asInt(map['buildNumber']);
    if (versionName == null || buildNumber == null) return null;

    final notes = _asString(map['releaseNotes']);
    return PublicRelease(
      platform: platform,
      versionName: versionName,
      buildNumber: buildNumber,
      releasedAt: _asDate(map['releasedAt']),
      // HTML・外部 URL を含む Notes は捨てる。
      releaseNotes: notes != null && !_looksUnsafe(notes) ? notes : null,
    );
  }
}

/// 公開 Release Snapshot。
@immutable
class ReleaseSnapshot {
  const ReleaseSnapshot({
    required this.schemaVersion,
    required this.snapshotVersion,
    required this.generatedAt,
    required this.policies,
    required this.latestReleases,
    required this.recentReleases,
  });

  final int schemaVersion;
  final int snapshotVersion;
  final DateTime? generatedAt;
  final Map<AppPlatform, UpdatePolicy> policies;
  final Map<AppPlatform, PublicRelease> latestReleases;
  final List<PublicRelease> recentReleases;

  UpdatePolicy? policyFor(AppPlatform? platform) =>
      platform == null ? null : policies[platform];

  PublicRelease? latestFor(AppPlatform? platform) =>
      platform == null ? null : latestReleases[platform];

  /// 対応している schemaVersion か（未知の版は保存も適用もしない）。
  static const int supportedSchemaVersion = 1;

  static ReleaseSnapshot? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);

    final schemaVersion = _asInt(map['schemaVersion']);
    // **未知の schemaVersion は取り込まない**（不正 Snapshot を保存しない）。
    if (schemaVersion == null || schemaVersion != supportedSchemaVersion) {
      return null;
    }

    final policies = <AppPlatform, UpdatePolicy>{};
    final rawPolicies = map['updatePolicies'];
    if (rawPolicies is Map) {
      rawPolicies.forEach((key, value) {
        final policy = UpdatePolicy.tryParse(key.toString(), value);
        if (policy != null) policies[policy.platform] = policy;
      });
    }

    final latest = <AppPlatform, PublicRelease>{};
    final rawLatest = map['latestReleases'];
    if (rawLatest is Map) {
      rawLatest.forEach((key, value) {
        final release =
            PublicRelease.tryParse(value, platformKey: key.toString());
        if (release != null) latest[release.platform] = release;
      });
    }

    final recent = <PublicRelease>[];
    final rawRecent = map['recentReleases'];
    if (rawRecent is List) {
      for (final item in rawRecent) {
        final release = PublicRelease.tryParse(item);
        if (release != null) recent.add(release);
      }
    }

    return ReleaseSnapshot(
      schemaVersion: schemaVersion,
      snapshotVersion: _asInt(map['snapshotVersion']) ?? 0,
      generatedAt: _asDate(map['generatedAt']),
      policies: policies,
      latestReleases: latest,
      recentReleases: recent,
    );
  }
}

// ------------------------------------------------------------
// 更新判定の結果
// ------------------------------------------------------------

/// アプリへ出す更新案内の種類。
enum UpdatePromptKind {
  /// 案内しない。
  none,

  /// 閉じられるバナー。アプリ機能は止めない。
  recommended,

  /// 更新するまでコア機能を使わせない（法務・サポートは開ける）。
  required,
}

/// 更新判定の結果。
@immutable
class UpdateDecision {
  const UpdateDecision({
    required this.kind,
    this.policy,
    this.downgradedFromRequired = false,
    this.reason,
  });

  const UpdateDecision.none({this.reason})
      : kind = UpdatePromptKind.none,
        policy = null,
        downgradedFromRequired = false;

  final UpdatePromptKind kind;
  final UpdatePolicy? policy;

  /// Cache が古くて required から recommended へ降格したか。
  final bool downgradedFromRequired;

  /// 判定理由（デバッグ用。UI へは出さない）。
  final String? reason;

  bool get blocksApp => kind == UpdatePromptKind.required;
}

// ------------------------------------------------------------
// パースヘルパー
// ------------------------------------------------------------

String? _asString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _asDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toUtc();
}

/// HTML・外部 URL・画像記法を含む文面を弾く（サーバーでも拒否している）。
bool _looksUnsafe(String text) {
  if (RegExp(r'<[A-Za-z!/]').hasMatch(text)) return true;
  if (RegExp(r'(https?://|www\.|data:|javascript:)', caseSensitive: false)
      .hasMatch(text)) {
    return true;
  }
  if (text.contains('![')) return true;
  return false;
}
