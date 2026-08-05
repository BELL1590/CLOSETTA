import 'package:flutter/foundation.dart';

/// サービス状況のモデル（Phase OPS-4）。
///
/// アプリは公開 Snapshot（Edge Function 経由）だけを扱う。
/// 内部 Incident・内部メモ・管理者 ID はサーバーが返さないが、
/// **万一含まれていても取り込まない**ようにここで allowlist 検証する。

/// サービス全体の状態（利用者向けの平易な表現）。
enum ServiceOverallStatus {
  operational('operational', '正常'),
  degraded('degraded', '一部機能で問題'),
  partialOutage('partial_outage', '一部機能で問題'),
  majorOutage('major_outage', '重大な障害'),
  maintenance('maintenance', 'メンテナンス中'),
  unknown('unknown', '確認中');

  const ServiceOverallStatus(this.key, this.label);

  final String key;
  final String label;

  static ServiceOverallStatus fromKey(String? key) {
    for (final value in ServiceOverallStatus.values) {
      if (value.key == key) return value;
    }
    return ServiceOverallStatus.unknown;
  }

  /// 正常のときはバナーも強調表示も出さない。
  bool get isNormal => this == ServiceOverallStatus.operational;
}

/// 構成要素の影響度。
enum ComponentImpact {
  operational('operational', '正常'),
  degraded('degraded', '動作が不安定'),
  partialOutage('partial_outage', '一部で利用できません'),
  majorOutage('major_outage', '利用できません'),
  maintenance('maintenance', 'メンテナンス中');

  const ComponentImpact(this.key, this.label);

  final String key;
  final String label;

  static ComponentImpact fromKey(String? key) {
    for (final value in ComponentImpact.values) {
      if (value.key == key) return value;
    }
    return ComponentImpact.operational;
  }
}

/// 障害の重大度。
enum IncidentSeverity {
  maintenance('maintenance', 'メンテナンス'),
  minor('minor', '軽微'),
  major('major', '重大'),
  critical('critical', '重大な障害');

  const IncidentSeverity(this.key, this.label);

  final String key;
  final String label;

  static IncidentSeverity fromKey(String? key) {
    for (final value in IncidentSeverity.values) {
      if (value.key == key) return value;
    }
    return IncidentSeverity.minor;
  }

  /// バナーを目立たせる対象か（色だけでなく文字でも示す）。
  bool get isSevere =>
      this == IncidentSeverity.major || this == IncidentSeverity.critical;
}

/// 障害の状態（利用者向け）。
enum IncidentPublicStatus {
  scheduled('scheduled', '予定'),
  investigating('investigating', '調査中'),
  identified('identified', '原因を確認中'),
  monitoring('monitoring', '復旧を確認中'),
  resolved('resolved', '解決済み');

  const IncidentPublicStatus(this.key, this.label);

  final String key;
  final String label;

  static IncidentPublicStatus? fromKey(String? key) {
    for (final value in IncidentPublicStatus.values) {
      if (value.key == key) return value;
    }
    // draft / cancelled / internal は公開 Snapshot に入らない。
    // 未知の状態は表示しない（勝手に「解決済み」等へ丸めない）。
    return null;
  }

  bool get isActive =>
      this == IncidentPublicStatus.investigating ||
      this == IncidentPublicStatus.identified ||
      this == IncidentPublicStatus.monitoring;
}

@immutable
class ServiceComponentStatus {
  const ServiceComponentStatus({
    required this.key,
    required this.name,
    required this.description,
    required this.impact,
    required this.sortOrder,
  });

  /// 内部 Key。**画面には表示しない**（並び替え・突合のみに使う）。
  final String key;
  final String name;
  final String? description;
  final ComponentImpact impact;
  final int sortOrder;

  static ServiceComponentStatus? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    final name = raw['name'];
    if (key is! String || key.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    final description = raw['description'];
    final sortOrder = raw['sortOrder'];
    return ServiceComponentStatus(
      key: key,
      name: name,
      description:
          description is String && description.isNotEmpty ? description : null,
      impact: ComponentImpact.fromKey(raw['impact'] as String?),
      sortOrder: sortOrder is num ? sortOrder.toInt() : 0,
    );
  }
}

/// 公開された時系列更新。**内部メモは含まれない。**
@immutable
class ServiceIncidentUpdate {
  const ServiceIncidentUpdate({
    required this.status,
    required this.message,
    required this.createdAt,
  });

  final IncidentPublicStatus? status;
  final String message;
  final DateTime? createdAt;

  static ServiceIncidentUpdate? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final message = raw['message'];
    if (message is! String || message.isEmpty) return null;
    // 万一 HTML が混ざっていたら取り込まない（描画もしない）。
    if (RegExp(r'<[A-Za-z!/]').hasMatch(message)) return null;
    return ServiceIncidentUpdate(
      status: IncidentPublicStatus.fromKey(raw['status'] as String?),
      message: message,
      createdAt: DateTime.tryParse('${raw['createdAt']}'),
    );
  }
}

@immutable
class ServiceIncident {
  const ServiceIncident({
    required this.publicId,
    required this.title,
    required this.summary,
    required this.severity,
    required this.status,
    required this.incidentType,
    required this.bannerEnabled,
    required this.bannerDismissible,
    required this.bannerPriority,
    required this.version,
    required this.componentKeys,
    required this.updates,
    required this.startedAt,
    required this.resolvedAt,
    required this.scheduledStartAt,
    required this.scheduledEndAt,
  });

  final String publicId;
  final String title;
  final String summary;
  final IncidentSeverity severity;
  final IncidentPublicStatus status;
  final String incidentType;
  final bool bannerEnabled;
  final bool bannerDismissible;
  final int bannerPriority;

  /// 公開更新が増えるたびに増える。Dismiss の判定に使う。
  final int version;

  final List<String> componentKeys;
  final List<ServiceIncidentUpdate> updates;
  final DateTime? startedAt;
  final DateTime? resolvedAt;
  final DateTime? scheduledStartAt;
  final DateTime? scheduledEndAt;

  bool get isActive => status.isActive;
  bool get isScheduled => status == IncidentPublicStatus.scheduled;
  bool get isResolved => status == IncidentPublicStatus.resolved;

  /// バナーに出せる状態か（解決済み・取消は出さない）。
  bool get canShowBanner => bannerEnabled && (isActive || isScheduled);

  static bool _containsHtml(String value) =>
      RegExp(r'<[A-Za-z!/]').hasMatch(value);

  static ServiceIncident? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final publicId = raw['publicId'];
    final title = raw['title'];
    final summary = raw['summary'];
    if (publicId is! String ||
        !RegExp(r'^INC-[0-9]{8}-[0-9A-Z]{6}$').hasMatch(publicId)) {
      return null;
    }
    if (title is! String || title.isEmpty || title.length > 120) return null;
    if (summary is! String || summary.isEmpty || summary.length > 500) {
      return null;
    }
    // HTML を含むものは取り込まない（描画もしない）。
    if (_containsHtml(title) || _containsHtml(summary)) return null;

    final status = IncidentPublicStatus.fromKey(raw['status'] as String?);
    if (status == null) return null;

    final rawComponents = raw['componentKeys'];
    final componentKeys = <String>[];
    if (rawComponents is List) {
      for (final item in rawComponents) {
        if (item is String && item.isNotEmpty) componentKeys.add(item);
      }
    }

    final rawUpdates = raw['updates'];
    final updates = <ServiceIncidentUpdate>[];
    if (rawUpdates is List) {
      for (final item in rawUpdates) {
        final update = ServiceIncidentUpdate.tryParse(item);
        if (update != null) updates.add(update);
      }
    }

    final version = raw['version'];
    final priority = raw['bannerPriority'];

    return ServiceIncident(
      publicId: publicId,
      title: title,
      summary: summary,
      severity: IncidentSeverity.fromKey(raw['severity'] as String?),
      status: status,
      incidentType: raw['incidentType'] is String
          ? raw['incidentType'] as String
          : 'incident',
      bannerEnabled: raw['bannerEnabled'] == true,
      bannerDismissible: raw['bannerDismissible'] != false,
      bannerPriority: priority is num ? priority.toInt() : 0,
      version: version is num && version > 0 ? version.toInt() : 1,
      componentKeys: componentKeys,
      updates: updates,
      startedAt: DateTime.tryParse('${raw['startedAt']}'),
      resolvedAt: DateTime.tryParse('${raw['resolvedAt']}'),
      scheduledStartAt: DateTime.tryParse('${raw['scheduledStartAt']}'),
      scheduledEndAt: DateTime.tryParse('${raw['scheduledEndAt']}'),
    );
  }
}

/// 公開ステータス Snapshot。
///
/// **上限**: Incident 100 件 / Update 1000 件（実装指示書 §13）。
/// 上限を超える Snapshot は不正として保存しない。
@immutable
class ServiceStatusSnapshot {
  const ServiceStatusSnapshot({
    required this.schemaVersion,
    required this.snapshotVersion,
    required this.overallStatus,
    required this.components,
    required this.incidents,
    required this.generatedAt,
  });

  static const int supportedSchemaVersion = 1;
  static const int maxIncidents = 100;
  static const int maxUpdates = 1000;

  final int schemaVersion;
  final int snapshotVersion;
  final ServiceOverallStatus overallStatus;
  final List<ServiceComponentStatus> components;
  final List<ServiceIncident> incidents;
  final DateTime? generatedAt;

  List<ServiceIncident> get activeIncidents =>
      incidents.where((i) => i.isActive).toList();

  List<ServiceIncident> get scheduledIncidents =>
      incidents.where((i) => i.isScheduled).toList();

  List<ServiceIncident> get resolvedIncidents =>
      incidents.where((i) => i.isResolved).toList();

  /// バナー候補（優先度が高い順、同率なら重大度が高い順）。
  List<ServiceIncident> get bannerCandidates {
    final candidates = incidents.where((i) => i.canShowBanner).toList();
    candidates.sort((a, b) {
      final byPriority = b.bannerPriority.compareTo(a.bannerPriority);
      if (byPriority != 0) return byPriority;
      return _severityRank(b.severity).compareTo(_severityRank(a.severity));
    });
    return candidates;
  }

  static int _severityRank(IncidentSeverity severity) {
    switch (severity) {
      case IncidentSeverity.critical:
        return 3;
      case IncidentSeverity.major:
        return 2;
      case IncidentSeverity.minor:
        return 1;
      case IncidentSeverity.maintenance:
        return 0;
    }
  }

  static ServiceStatusSnapshot? tryParse(Object? raw) {
    if (raw is! Map) return null;

    final schemaVersion = raw['schemaVersion'];
    if (schemaVersion is! num ||
        schemaVersion.toInt() != supportedSchemaVersion) {
      // 未知の schema は取り込まない（既存のキャッシュを維持する）。
      return null;
    }

    final rawIncidents = raw['incidents'];
    if (rawIncidents is List && rawIncidents.length > maxIncidents) return null;

    final incidents = <ServiceIncident>[];
    var updateCount = 0;
    if (rawIncidents is List) {
      final seen = <String>{};
      for (final item in rawIncidents) {
        final incident = ServiceIncident.tryParse(item);
        if (incident == null) continue;
        // public_id の重複は不正とみなす。
        if (!seen.add(incident.publicId)) return null;
        updateCount += incident.updates.length;
        if (updateCount > maxUpdates) return null;
        incidents.add(incident);
      }
    }

    final rawComponents = raw['components'];
    final components = <ServiceComponentStatus>[];
    if (rawComponents is List) {
      for (final item in rawComponents) {
        final component = ServiceComponentStatus.tryParse(item);
        if (component != null) components.add(component);
      }
    }
    components.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final snapshotVersion = raw['snapshotVersion'];

    return ServiceStatusSnapshot(
      schemaVersion: supportedSchemaVersion,
      snapshotVersion: snapshotVersion is num && snapshotVersion > 0
          ? snapshotVersion.toInt()
          : 0,
      overallStatus:
          ServiceOverallStatus.fromKey(raw['overallStatus'] as String?),
      components: components,
      incidents: incidents,
      generatedAt: DateTime.tryParse('${raw['generatedAt']}'),
    );
  }
}

/// 端末に保存する「閉じた告知」の記録（Phase OPS-4 §12.4）。
@immutable
class DismissedBanner {
  const DismissedBanner({
    required this.incidentPublicId,
    required this.incidentVersion,
    required this.dismissedAt,
  });

  final String incidentPublicId;
  final int incidentVersion;
  final DateTime dismissedAt;

  Map<String, dynamic> toJson() => {
        'incidentPublicId': incidentPublicId,
        'incidentVersion': incidentVersion,
        'dismissedAt': dismissedAt.toIso8601String(),
      };

  static DismissedBanner? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final publicId = raw['incidentPublicId'];
    final version = raw['incidentVersion'];
    if (publicId is! String || publicId.isEmpty) return null;
    if (version is! num || version < 1) return null;
    return DismissedBanner(
      incidentPublicId: publicId,
      incidentVersion: version.toInt(),
      dismissedAt: DateTime.tryParse('${raw['dismissedAt']}') ?? DateTime.now(),
    );
  }
}
