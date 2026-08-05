import 'package:flutter_test/flutter_test.dart';

import 'package:closetta/data/models/service_status.dart';
import 'package:closetta/data/repositories/service_status_repository.dart';
import 'package:closetta/features/status/providers/service_status_providers.dart';

/// Phase OPS-4：サービス状況 Snapshot の検証とバナー判定。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  Map<String, Object?> incident({
    String publicId = 'INC-20260110-AB12CD',
    String title = '一部の機能で不具合が発生しています',
    String summary = '調査を行っています。',
    String severity = 'major',
    String status = 'investigating',
    bool bannerEnabled = true,
    bool bannerDismissible = true,
    int bannerPriority = 10,
    int version = 1,
    List<Object?>? updates,
  }) =>
      {
        'publicId': publicId,
        'title': title,
        'summary': summary,
        'severity': severity,
        'status': status,
        'incidentType': 'incident',
        'bannerEnabled': bannerEnabled,
        'bannerDismissible': bannerDismissible,
        'bannerPriority': bannerPriority,
        'version': version,
        'componentKeys': const ['authentication'],
        'updates': updates ?? const [],
        'startedAt': '2026-01-10T09:00:00.000Z',
      };

  Map<String, Object?> snapshot({
    Object? schemaVersion = 1,
    int snapshotVersion = 5,
    String overallStatus = 'partial_outage',
    List<Object?>? incidents,
    List<Object?>? components,
  }) =>
      {
        'schemaVersion': schemaVersion,
        'snapshotVersion': snapshotVersion,
        'overallStatus': overallStatus,
        'generatedAt': '2026-01-10T10:00:00.000Z',
        'components': components ??
            const [
              {
                'key': 'authentication',
                'name': 'ログイン',
                'description': 'ログイン・アカウント',
                'sortOrder': 20,
                'impact': 'partial_outage',
              },
            ],
        'incidents': incidents ?? [incident()],
      };

  group('ServiceOverallStatus', () {
    test('key から復元できる', () {
      expect(ServiceOverallStatus.fromKey('operational'),
          ServiceOverallStatus.operational);
      expect(ServiceOverallStatus.fromKey('major_outage'),
          ServiceOverallStatus.majorOutage);
      expect(ServiceOverallStatus.fromKey('maintenance'),
          ServiceOverallStatus.maintenance);
    });

    test('未知の key は「確認中」（正常と断定しない）', () {
      expect(ServiceOverallStatus.fromKey('unknown_state'),
          ServiceOverallStatus.unknown);
      expect(ServiceOverallStatus.fromKey(null), ServiceOverallStatus.unknown);
      expect(ServiceOverallStatus.unknown.isNormal, isFalse);
    });

    test('すべての状態に日本語ラベルがある（色だけに依存しない）', () {
      for (final status in ServiceOverallStatus.values) {
        expect(status.label.isNotEmpty, isTrue, reason: status.key);
      }
    });
  });

  group('IncidentPublicStatus', () {
    test('公開 Snapshot に入る状態だけを解釈する', () {
      expect(IncidentPublicStatus.fromKey('investigating'),
          IncidentPublicStatus.investigating);
      expect(IncidentPublicStatus.fromKey('resolved'),
          IncidentPublicStatus.resolved);
    });

    test('draft / cancelled / 未知は null（勝手に丸めない）', () {
      expect(IncidentPublicStatus.fromKey('draft'), isNull);
      expect(IncidentPublicStatus.fromKey('cancelled'), isNull);
      expect(IncidentPublicStatus.fromKey('unknown'), isNull);
      expect(IncidentPublicStatus.fromKey(null), isNull);
    });

    test('isActive が調査中・原因特定・経過観察で true', () {
      expect(IncidentPublicStatus.investigating.isActive, isTrue);
      expect(IncidentPublicStatus.identified.isActive, isTrue);
      expect(IncidentPublicStatus.monitoring.isActive, isTrue);
      expect(IncidentPublicStatus.resolved.isActive, isFalse);
      expect(IncidentPublicStatus.scheduled.isActive, isFalse);
    });
  });

  group('ServiceIncident.tryParse', () {
    test('正しい JSON を読める', () {
      final parsed = ServiceIncident.tryParse(incident());
      expect(parsed, isNotNull);
      expect(parsed!.publicId, 'INC-20260110-AB12CD');
      expect(parsed.severity, IncidentSeverity.major);
      expect(parsed.status, IncidentPublicStatus.investigating);
    });

    test('public_id の形式が違えば捨てる', () {
      expect(ServiceIncident.tryParse(incident(publicId: 'INC-1')), isNull);
      expect(
        ServiceIncident.tryParse(incident(publicId: 'CLST-20260110-AB12CD')),
        isNull,
      );
    });

    test('title / summary に HTML があれば取り込まない', () {
      expect(
        ServiceIncident.tryParse(incident(title: '<b>障害</b>')),
        isNull,
      );
      expect(
        ServiceIncident.tryParse(incident(summary: '<script>x</script>')),
        isNull,
      );
    });

    test('文字数上限を超えたら捨てる', () {
      expect(ServiceIncident.tryParse(incident(title: 'あ' * 121)), isNull);
      expect(ServiceIncident.tryParse(incident(summary: 'あ' * 501)), isNull);
    });

    test('未知の status は捨てる（表示しない）', () {
      expect(ServiceIncident.tryParse(incident(status: 'draft')), isNull);
      expect(ServiceIncident.tryParse(incident(status: 'cancelled')), isNull);
    });

    test('HTML を含む Update を落として残りを読む', () {
      final parsed = ServiceIncident.tryParse(incident(updates: [
        {'status': 'investigating', 'message': '調査中です。'},
        {'status': 'identified', 'message': '<b>原因</b>'},
        'not a map',
        {'status': 'monitoring', 'message': '復旧を確認中です。'},
      ]));
      expect(parsed!.updates.length, 2);
    });

    test('canShowBanner が解決済みで false', () {
      final active = ServiceIncident.tryParse(incident())!;
      final resolved = ServiceIncident.tryParse(incident(status: 'resolved'))!;
      expect(active.canShowBanner, isTrue);
      expect(resolved.canShowBanner, isFalse);
    });

    test('bannerEnabled が false ならバナーに出ない', () {
      final parsed = ServiceIncident.tryParse(incident(bannerEnabled: false))!;
      expect(parsed.canShowBanner, isFalse);
    });

    test('bannerDismissible の既定は true（欠損時も閉じられる）', () {
      final raw = incident();
      raw.remove('bannerDismissible');
      expect(ServiceIncident.tryParse(raw)!.bannerDismissible, isTrue);
    });
  });

  group('ServiceStatusSnapshot.tryParse', () {
    test('正しい Snapshot を読める', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot());
      expect(parsed, isNotNull);
      expect(parsed!.snapshotVersion, 5);
      expect(parsed.overallStatus, ServiceOverallStatus.partialOutage);
      expect(parsed.incidents.length, 1);
      expect(parsed.components.length, 1);
    });

    test('schemaVersion 不一致は取り込まない', () {
      expect(
          ServiceStatusSnapshot.tryParse(snapshot(schemaVersion: 2)), isNull);
      expect(
        ServiceStatusSnapshot.tryParse(snapshot(schemaVersion: null)),
        isNull,
      );
    });

    test('Incident 100 件超は取り込まない', () {
      final many = List.generate(
        101,
        (i) => incident(
            publicId:
                'INC-20260110-${i.toString().padLeft(6, '0').substring(0, 6)}'),
      );
      expect(ServiceStatusSnapshot.tryParse(snapshot(incidents: many)), isNull);
    });

    test('Update 1000 件超は取り込まない', () {
      final updates = List.generate(
        501,
        (i) => {'status': 'investigating', 'message': '更新 $i'},
      );
      expect(
        ServiceStatusSnapshot.tryParse(snapshot(incidents: [
          incident(publicId: 'INC-20260110-AAAAAA', updates: updates),
          incident(publicId: 'INC-20260110-BBBBBB', updates: updates),
        ])),
        isNull,
      );
    });

    test('public_id の重複は不正として拒否する', () {
      expect(
        ServiceStatusSnapshot.tryParse(snapshot(incidents: [
          incident(),
          incident(),
        ])),
        isNull,
      );
    });

    test('Component が sortOrder 順に並ぶ', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot(components: const [
        {'key': 'b', 'name': 'B', 'sortOrder': 20, 'impact': 'operational'},
        {'key': 'a', 'name': 'A', 'sortOrder': 10, 'impact': 'degraded'},
      ]));
      expect(parsed!.components.first.name, 'A');
    });

    test('壊れた Incident を落として残りを読む', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot(incidents: [
        incident(publicId: 'INC-20260110-AAAAAA'),
        incident(publicId: 'bad-id'),
        'not a map',
        incident(publicId: 'INC-20260110-BBBBBB'),
      ]));
      expect(parsed!.incidents.length, 2);
    });

    test('active / scheduled / resolved を分けて取り出せる', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot(incidents: [
        incident(publicId: 'INC-20260110-AAAAAA', status: 'investigating'),
        incident(publicId: 'INC-20260110-BBBBBB', status: 'scheduled'),
        incident(publicId: 'INC-20260110-CCCCCC', status: 'resolved'),
      ]));
      expect(parsed!.activeIncidents.length, 1);
      expect(parsed.scheduledIncidents.length, 1);
      expect(parsed.resolvedIncidents.length, 1);
    });

    test('バナー候補が優先度→重大度の順に並ぶ', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot(incidents: [
        incident(
            publicId: 'INC-20260110-AAAAAA',
            bannerPriority: 5,
            severity: 'critical'),
        incident(
            publicId: 'INC-20260110-BBBBBB',
            bannerPriority: 50,
            severity: 'minor'),
        incident(
            publicId: 'INC-20260110-CCCCCC',
            bannerPriority: 50,
            severity: 'critical'),
      ]));
      final candidates = parsed!.bannerCandidates;
      expect(candidates.first.publicId, 'INC-20260110-CCCCCC');
      expect(candidates[1].publicId, 'INC-20260110-BBBBBB');
    });

    test('解決済みはバナー候補に入らない', () {
      final parsed = ServiceStatusSnapshot.tryParse(snapshot(incidents: [
        incident(status: 'resolved'),
      ]));
      expect(parsed!.bannerCandidates, isEmpty);
    });

    test('Map 以外は null', () {
      expect(ServiceStatusSnapshot.tryParse('文字列'), isNull);
      expect(ServiceStatusSnapshot.tryParse(null), isNull);
    });
  });

  group('DismissedBanner', () {
    test('publicId と version が必要', () {
      expect(DismissedBanner.tryParse({'incidentVersion': 1}), isNull);
      expect(
        DismissedBanner.tryParse({
          'incidentPublicId': 'INC-20260110-AB12CD',
          'incidentVersion': 0,
        }),
        isNull,
      );
    });

    test('往復できる', () {
      final entry = DismissedBanner(
        incidentPublicId: 'INC-20260110-AB12CD',
        incidentVersion: 3,
        dismissedAt: DateTime.utc(2026, 1, 10),
      );
      final restored = DismissedBanner.tryParse(entry.toJson());
      expect(restored!.incidentPublicId, entry.incidentPublicId);
      expect(restored.incidentVersion, 3);
    });
  });

  group('再取得の間隔', () {
    final now = DateTime(2026, 1, 10, 12, 0, 0);

    test('間隔は 5 分（実装指示書 §13）', () {
      expect(serviceStatusRefreshInterval, const Duration(minutes: 5));
      expect(
          ServiceStatusRepository.refreshInterval, const Duration(minutes: 5));
    });

    test('未取得なら取得する', () {
      expect(shouldRefreshServiceStatus(null, now: now), isTrue);
    });

    test('5 分未満なら取得しない', () {
      expect(
        shouldRefreshServiceStatus(
            now.subtract(const Duration(minutes: 4, seconds: 59)),
            now: now),
        isFalse,
      );
    });

    test('5 分以上なら取得する', () {
      expect(
        shouldRefreshServiceStatus(now.subtract(const Duration(minutes: 5)),
            now: now),
        isTrue,
      );
    });
  });

  group('ServiceStatusResult', () {
    test('snapshot が無ければ hasData が false（正常と断定しない）', () {
      const result = ServiceStatusResult(
        snapshot: null,
        isFromCache: true,
        fetchedAt: null,
      );
      expect(result.hasData, isFalse);
    });
  });
}
