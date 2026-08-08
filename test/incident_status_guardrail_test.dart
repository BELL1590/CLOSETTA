import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-4：障害管理・公開ステータスのセキュリティをソース検査で担保する。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  final sql =
      readSourceSync('supabase/migrations/0034_ops_incident_status.sql');
  final statusFn =
      readSourceSync('supabase/functions/get-public-service-status/index.ts');
  final cronFn =
      readSourceSync('supabase/functions/process-scheduled-incidents/index.ts');

  final model = readSourceSync('lib/data/models/service_status.dart');
  final repository =
      readSourceSync('lib/data/repositories/service_status_repository.dart');
  final localSource = readSourceSync(
      'lib/data/datasources/status/service_status_local_datasource.dart');
  final remoteSource = readSourceSync(
      'lib/data/datasources/status/service_status_remote_datasource.dart');
  final statusScreen =
      readSourceSync('lib/features/status/screens/service_status_screen.dart');
  final banner =
      readSourceSync('lib/features/status/widgets/service_status_banner.dart');
  final homeScreen =
      readSourceSync('lib/features/home/screens/home_screen.dart');
  final validator =
      readSourceSync('lib/domain/services/push/push_route_validator.dart');

  final flat = sql.replaceAll(RegExp(r'\s+'), ' ');
  // 「internal_note は含めない」のような注釈で誤検知しないよう、
  // 本文検査にはコメントを除いた SQL を使う。
  final sqlCode = stripSqlComments(sql);

  final incidentTables = <String>[
    'service_components',
    'service_incidents',
    'incident_components',
    'incident_updates',
    'incident_events',
    'public_status_snapshots',
  ];

  // ------------------------------------------------------------
  // RLS / 権限
  // ------------------------------------------------------------
  group('管理テーブルをブラウザから書けない', () {
    test('SELECT ポリシーだけを作る', () {
      // `select ... for update skip locked`（行ロック）を拾わないよう、
      // **create policy 宣言の中だけ**を見る。
      final kinds = RegExp(r'create policy "[^"]+" on [\w.]+ for (\w+)')
          .allMatches(flat)
          .map((m) => m.group(1))
          .toSet();
      expect(kinds, isNotEmpty);
      expect(kinds.difference({'select'}), isEmpty,
          reason: 'SELECT 以外のポリシーがある: $kinds');
    });

    test('SELECT ポリシーが incident.read を要求する', () {
      final policies = RegExp(r'create policy "[^"]+"[\s\S]*?;')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      expect(policies, isNotEmpty);
      for (final policy in policies) {
        expect(policy.contains("has_admin_permission('incident.read')"), isTrue,
            reason: policy.split('\n').first);
      }
    });

    test('Public Snapshot テーブルにポリシーを作らない', () {
      expect(flat.contains('create policy "public_status_snapshots'), isFalse);
      expect(flat.contains('on public.public_status_snapshots for'), isFalse);
    });

    test('全テーブルで RLS を有効化する', () {
      for (final table in incidentTables) {
        expect(
          flat.contains('alter table public.$table enable row level security'),
          isTrue,
          reason: table,
        );
      }
    });

    test('全テーブルを public / anon / authenticated から revoke する', () {
      for (final table in incidentTables) {
        expect(
          flat.contains(
              'revoke all on table public.$table from public, anon, authenticated'),
          isTrue,
          reason: table,
        );
      }
    });

    test('authenticated へ insert / update / delete を grant しない', () {
      for (final table in incidentTables) {
        for (final action in ['insert', 'update', 'delete']) {
          expect(
            RegExp('grant [^;]*$action[^;]*on table public\\.$table'
                    '[^;]*to authenticated')
                .hasMatch(flat),
            isFalse,
            reason: '$table / $action',
          );
        }
      }
    });

    test('Public Snapshot を authenticated へ grant しない', () {
      expect(
        RegExp(r'grant [^;]*on table public\.public_status_snapshots'
                r'[^;]*to authenticated')
            .hasMatch(flat),
        isFalse,
      );
    });

    test('anon へ grant しない', () {
      expect(RegExp(r'grant [^;]*to anon').hasMatch(flat), isFalse);
    });
  });

  group('security definer の作法', () {
    test('すべての関数が set search_path = public を持つ', () {
      final definers = RegExp(
              r'create or replace function public\.\w+\([\s\S]*?\n(as )?\$\$')
          .allMatches(sql)
          .map((m) => m.group(0)!)
          .where((body) => body.contains('security definer'));
      expect(definers, isNotEmpty);
      for (final body in definers) {
        expect(body.contains('set search_path = public'), isTrue,
            reason: body.split('\n').first);
      }
    });

    test('すべての関数を public, anon から revoke する', () {
      final names = RegExp(r'create or replace function public\.(\w+)\(')
          .allMatches(sql)
          .map((m) => m.group(1)!)
          .toSet();
      expect(names, isNotEmpty);
      for (final name in names) {
        expect(flat.contains('revoke all on function public.$name('), isTrue,
            reason: name);
      }
    });

    test('書き込み RPC が incident.write を要求する', () {
      for (final name in [
        'save_ops_incident_draft',
        'publish_ops_incident',
        'schedule_ops_maintenance',
        'add_ops_incident_update',
        'change_ops_incident_status',
        'set_ops_incident_components',
        'set_ops_incident_banner',
        'save_ops_service_component',
        'rebuild_ops_status_snapshot',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: name);
        expect(body!.contains("incident_require('incident.write')"), isTrue,
            reason: name);
      }
    });

    test('参照 RPC が incident.read を要求する', () {
      for (final name in [
        'get_ops_incident',
        'get_ops_incident_timeline',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: name);
        expect(body!.contains("incident_require('incident.read')"), isTrue,
            reason: name);
      }
      // SQL 関数の集計 2 種は has_admin_permission を直接呼ぶ。
      expect(sql.contains("has_admin_permission('incident.read')"), isTrue);
    });

    test('AAL2 は has_admin_permission に集約されている（0028）', () {
      final base =
          readSourceSync('supabase/migrations/0028_ops_admin_rbac_audit.sql');
      expect(base.contains("auth.jwt() ->> 'aal'"), isTrue);
      expect(base.contains("'aal2'"), isTrue);
    });

    test('Snapshot 生成・Worker を authenticated へ grant しない', () {
      for (final name in [
        'build_public_status_payload',
        'rebuild_public_status_snapshot',
        'get_public_status_snapshot',
        'process_scheduled_incidents',
        'incident_require',
        'incident_fetch',
        'generate_incident_public_id',
      ]) {
        final grants =
            RegExp('grant execute on function public\\.$name\\([^;]*;')
                .allMatches(flat)
                .map((m) => m.group(0)!)
                .join('\n');
        expect(grants.contains('to authenticated'), isFalse, reason: name);
        expect(grants.contains('to service_role'), isTrue, reason: name);
      }
    });
  });

  // ------------------------------------------------------------
  // 公開文と内部メモの分離
  // ------------------------------------------------------------
  group('公開文と内部メモを混ぜない', () {
    final payload = RegExp(
            r'create or replace function public\.build_public_status_payload\('
            r'[\s\S]*?\$\$;')
        .firstMatch(sqlCode)
        ?.group(0);

    test('Snapshot 生成関数が見つかる', () {
      expect(payload, isNotNull);
    });

    test('Snapshot に internal_note を入れない', () {
      expect(payload!.contains('internal_note'), isFalse);
    });

    test('Snapshot は is_public な Update だけを拾う', () {
      expect(payload!.contains('u.is_public'), isTrue);
      expect(payload.contains('u.public_message is not null'), isTrue);
    });

    test('Snapshot は public な Incident だけを拾う', () {
      expect(payload!.contains("si.visibility = 'public'"), isTrue);
    });

    test('Snapshot に created_by / updated_by を入れない', () {
      expect(payload!.contains('created_by'), isFalse);
      expect(payload.contains('updated_by'), isFalse);
    });

    test('Snapshot に管理者 ID・Audit・Ticket ID・User 情報を入れない', () {
      for (final banned in [
        'admin_users',
        'admin_audit_logs',
        'auth.uid()',
        'ticket_id',
        'user_id',
        'contact_email',
      ]) {
        expect(payload!.contains(banned), isFalse, reason: banned);
      }
    });

    test('公開判定に is_public の CHECK がある', () {
      expect(
        flat.contains('check (not is_public or public_message is not null)'),
        isTrue,
      );
    });

    test('Update の version が上書きされない（unique）', () {
      expect(flat.contains('unique (incident_id, version)'), isTrue);
    });

    test('公開文と内部メモが別の引数で渡される', () {
      final body =
          RegExp(r'create or replace function public\.add_ops_incident_update\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(body.contains('p_public_message'), isTrue);
      expect(body.contains('p_internal_note'), isTrue);
    });
  });

  // ------------------------------------------------------------
  // 内容検証（HTML・URL）
  // ------------------------------------------------------------
  group('HTML・画像・外部 URL を拒否する', () {
    test('検証関数が HTML / URL / 画像を拒否する', () {
      final body = RegExp(
              r'create or replace function public\.incident_assert_safe_text\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains(r'<[A-Za-z!/]'), isTrue);
      expect(body.contains('https?://'), isTrue);
      expect(body.contains(r'!\['), isTrue);
      expect(body.contains('INCIDENT_INVALID_CONTENT'), isTrue);
    });

    test('title / summary / 公開文 / 内部メモを検証する', () {
      for (final name in [
        'save_ops_incident_draft',
        'add_ops_incident_update',
        'change_ops_incident_status',
        'save_ops_service_component',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body!.contains('incident_assert_safe_text'), isTrue,
            reason: name);
      }
    });

    test('関連 FAQ は slug 形式のみ（URL を入れられない）', () {
      expect(
        flat.contains(
            r"check (related_faq_slug is null or related_faq_slug ~ '^[a-z0-9][a-z0-9-]{1,79}$')"),
        isTrue,
      );
    });

    test('文字数の上限が CHECK で固定されている', () {
      expect(flat.contains('check (length(title) between 1 and 120)'), isTrue);
      expect(
          flat.contains('check (length(summary) between 1 and 500)'), isTrue);
      expect(
        flat.contains(
            'check (public_message is null or length(public_message) between 1 and 2000)'),
        isTrue,
      );
      expect(
        flat.contains(
            'check (internal_note is null or length(internal_note) <= 4000)'),
        isTrue,
      );
    });
  });

  // ------------------------------------------------------------
  // 状態遷移 / Optimistic Lock
  // ------------------------------------------------------------
  group('状態遷移と Optimistic Lock', () {
    test('遷移表を関数で固定している', () {
      expect(
        sql.contains(
            'create or replace function public.incident_transition_allowed'),
        isTrue,
      );
    });

    test('status / severity / visibility / type が allowlist 化されている', () {
      expect(flat.contains('service_incidents_status_check'), isTrue);
      expect(flat.contains('service_incidents_severity_check'), isTrue);
      expect(flat.contains('service_incidents_visibility_check'), isTrue);
      expect(flat.contains('service_incidents_type_check'), isTrue);
    });

    test('状態変更が遷移表を通す', () {
      for (final name in [
        'change_ops_incident_status',
        'schedule_ops_maintenance',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)!
            .group(0)!;
        expect(body.contains('incident_transition_allowed'), isTrue,
            reason: name);
        expect(body.contains('INCIDENT_INVALID_TRANSITION'), isTrue,
            reason: name);
      }
    });

    test('解決・取消でバナーを OFF にする', () {
      final body = RegExp(
              r'create or replace function public\.change_ops_incident_status\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(
          body.contains("when p_status in ('resolved', 'cancelled')"), isTrue);
    });

    test('公開中の解決に公開 Update を必須にする', () {
      final body = RegExp(
              r'create or replace function public\.change_ops_incident_status\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("p_status = 'resolved'"), isTrue);
      expect(body.contains("v_incident.visibility = 'public'"), isTrue);
    });

    test('書き込み RPC が expected_version を受け取る', () {
      for (final name in [
        'save_ops_incident_draft',
        'publish_ops_incident',
        'schedule_ops_maintenance',
        'add_ops_incident_update',
        'change_ops_incident_status',
        'set_ops_incident_components',
        'set_ops_incident_banner',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)!
            .group(0)!;
        expect(body.contains('p_expected_version'), isTrue, reason: name);
      }
    });

    test('不一致は 40001 を投げる', () {
      final body =
          RegExp(r'create or replace function public\.incident_assert_version\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(body.contains('40001'), isTrue);
      expect(body.contains('INCIDENT_VERSION_CONFLICT'), isTrue);
    });

    test('メンテナンス期間が start < end / 180 日以内', () {
      expect(
        flat.contains('check (scheduled_start_at is null '
            'or scheduled_end_at is null '
            'or scheduled_start_at < scheduled_end_at)'),
        isTrue,
      );
      expect(sql.contains("interval '180 days'"), isTrue);
    });
  });

  // ------------------------------------------------------------
  // Snapshot / Public API
  // ------------------------------------------------------------
  group('Public Snapshot', () {
    test('1MB 上限が CHECK にある', () {
      expect(
          flat.contains('check (pg_column_size(payload) <= 1048576)'), isTrue);
    });

    test('checksum が md5(payload)', () {
      expect(sql.contains('md5(v_payload::text)'), isTrue);
    });

    test('version が sequence から採番される', () {
      expect(sql.contains("nextval('public.status_snapshot_version_seq')"),
          isTrue);
    });

    test('同一版なら本文を返さない', () {
      final body = RegExp(
              r'create or replace function public\.get_public_status_snapshot\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("'updated', false"), isTrue);
    });

    test('Edge Function が Rate Limit と 1MB 上限を持つ', () {
      expect(statusFn.contains('rateLimited'), isTrue);
      expect(statusFn.contains('MAX_PAYLOAD_BYTES'), isTrue);
      expect(statusFn.contains('Cache-Control'), isTrue);
      expect(statusFn.contains('ETag'), isTrue);
    });

    test('Edge Function が管理テーブルへ直接アクセスしない', () {
      for (final table in incidentTables) {
        expect(statusFn.contains('.from("$table")'), isFalse, reason: table);
      }
      expect(statusFn.contains('get_public_status_snapshot'), isTrue);
    });

    test('Edge Function が内部詳細を返さない', () {
      expect(statusFn.contains('STATUS_FETCH_FAILED'), isTrue);
      expect(statusFn.contains('error.message'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // Scheduled Worker
  // ------------------------------------------------------------
  group('予定メンテナンス Worker', () {
    test('Cron 専用 Secret を検証する', () {
      expect(cronFn.contains('INCIDENT_CRON_TOKEN'), isTrue);
      expect(cronFn.contains('x-incident-cron-token'), isTrue);
      expect(cronFn.contains('401'), isTrue);
      expect(cronFn.contains('500'), isTrue);
    });

    test('skip locked を使う', () {
      final body = RegExp(
              r'create or replace function public\.process_scheduled_incidents\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('for update skip locked'), isTrue);
    });

    test('自動で resolved にしない', () {
      final body = RegExp(
              r'create or replace function public\.process_scheduled_incidents\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("set status = 'resolved'"), isFalse);
      expect(body.contains("'schedule_overdue'"), isTrue);
    });

    test('Worker から Push を送らない', () {
      expect(cronFn.contains('fcm'), isFalse);
      expect(cronFn.contains('notification_jobs'), isFalse);
      expect(cronFn.contains('device_push_tokens'), isFalse);
    });

    test('ログに Incident ID・本文を出さない', () {
      final logs = RegExp(r'console\.(log|info|warn|error)\([\s\S]*?\);')
          .allMatches(cronFn)
          .map((m) => m.group(0)!)
          .join('\n');
      expect(logs.contains('incident_id'), isFalse);
      expect(logs.contains('title'), isFalse);
      expect(logs.contains('summary'), isFalse);
    });

    test('単一ファイル（../_shared を import しない）', () {
      for (final fn in [statusFn, cronFn]) {
        expect(fn.contains('../_shared'), isFalse);
      }
    });

    test('service_role key をハードコードしない', () {
      for (final fn in [statusFn, cronFn]) {
        expect(fn.contains('SUPABASE_SERVICE_ROLE_KEY'), isTrue);
        expect(RegExp(r'eyJ[A-Za-z0-9_-]{10,}').hasMatch(fn), isFalse);
      }
    });
  });

  // ------------------------------------------------------------
  // Push を自動送信しない
  // ------------------------------------------------------------
  group('Incident から Push を自動送信しない', () {
    test('migration が notification_jobs へ INSERT しない', () {
      expect(sql.contains('insert into public.notification_jobs'), isFalse);
      expect(sql.contains('enqueue'), isFalse);
    });

    test('migration が Push 基盤を触らない', () {
      expect(sql.contains('device_push_tokens'), isFalse);
      expect(sql.contains('notification_broadcasts'), isFalse);
      expect(sql.contains('fcm'), isFalse);
    });

    test('Push type allowlist を増やしていない', () {
      final types = RegExp(r'kPushTypeAllowlist = \{([\s\S]*?)\};')
          .firstMatch(validator)!
          .group(1)!;
      final entries = RegExp(r"'([a-z_]+)'")
          .allMatches(types)
          .map((m) => m.group(1)!)
          .toSet();
      expect(entries, {
        'daily_outfit_reminder',
        'wear_log_reminder',
        'admin_test',
        'admin_broadcast',
        'support_reply',
      });
      expect(entries.contains('incident'), isFalse);
    });

    test('Push route allowlist にサービス状況を追加していない', () {
      final routes = RegExp(r'kPushRouteAllowlist = \{([\s\S]*?)\};')
          .firstMatch(validator)!
          .group(1)!;
      expect(routes.contains('serviceStatus'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // 監査
  // ------------------------------------------------------------
  group('監査ログに本文を保存しない', () {
    test('log_admin_audit へ本文をそのまま渡さない', () {
      final calls = RegExp(r'perform public\.log_admin_audit\([\s\S]*?\);')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      expect(calls, isNotEmpty);
      for (final call in calls) {
        // `length(p_title)` のように長さだけを渡すのは許す。
        for (final param in const [
          'p_public_message',
          'p_internal_note',
          'p_summary',
          'p_title',
        ]) {
          expect(passesRawArgument(call, param), isFalse,
              reason: '$param を素で渡している: $call');
        }
      }
    });

    test('本文は文字数だけを記録する', () {
      expect(sql.contains("'titleLength', length(p_title)"), isTrue);
      expect(sql.contains("'summaryLength', length(p_summary)"), isTrue);
      expect(sql.contains("'publicMessageLength'"), isTrue);
      expect(sql.contains("'internalNoteLength'"), isTrue);
    });

    test('イベント metadata に本文を入れない', () {
      final inserts = RegExp(r'insert into public\.incident_events[\s\S]*?;')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      expect(inserts, isNotEmpty);
      for (final insert in inserts) {
        expect(insert.contains('p_public_message'), isFalse, reason: insert);
        expect(insert.contains('p_internal_note'), isFalse, reason: insert);
        expect(insert.contains('p_title'), isFalse, reason: insert);
      }
    });
  });

  // ------------------------------------------------------------
  // Flutter 側
  // ------------------------------------------------------------
  group('Flutter は公開 Snapshot だけを扱う', () {
    test('管理テーブルを直接参照しない', () {
      final sources = <String>[
        model,
        repository,
        localSource,
        remoteSource,
        statusScreen,
        banner,
      ];
      for (final source in sources) {
        for (final table in incidentTables) {
          expect(source.contains(".from('$table')"), isFalse, reason: table);
        }
        expect(source.contains('.rpc('), isFalse);
      }
    });

    test('lib 配下から障害管理テーブルへ触っていない', () {
      for (final file in dartSources('lib')) {
        for (final table in incidentTables) {
          expect(file.source.contains(".from('$table')"), isFalse,
              reason: '${file.path} / $table');
        }
      }
    });

    test('Edge Function 名を定数で持つ', () {
      expect(remoteSource.contains('get-public-service-status'), isTrue);
    });

    test('Snapshot の上限を持つ', () {
      expect(model.contains('maxIncidents = 100'), isTrue);
      expect(model.contains('maxUpdates = 1000'), isTrue);
      expect(model.contains('supportedSchemaVersion = 1'), isTrue);
    });

    test('HTML を含む本文を取り込まない', () {
      expect(model.contains(r'<[A-Za-z!/]'), isTrue);
    });

    test('本文を Text で描画する（HTML を解釈しない）', () {
      for (final source in [statusScreen, banner]) {
        expect(source.contains('Html('), isFalse);
        expect(source.contains('WebView'), isFalse);
        expect(source.contains('GestureRecognizer'), isFalse);
        expect(source.contains('launchUrl'), isFalse);
      }
    });

    test('内部 Key・管理者 ID を画面へ出さない', () {
      for (final source in [statusScreen, banner]) {
        expect(source.contains('component.key'), isFalse);
        expect(source.contains('adminId'), isFalse);
        expect(source.contains('createdBy'), isFalse);
      }
    });

    test('内部メモを扱うコードが無い', () {
      for (final source in [model, repository, statusScreen, banner]) {
        expect(source.contains('internalNote'), isFalse);
        expect(source.contains('internal_note'), isFalse);
      }
    });

    test('端末保存は LocalDataSource 経由のみ', () {
      expect(localSource.contains('SharedPreferences'), isTrue);
      for (final source in [statusScreen, banner, model]) {
        expect(source.contains('SharedPreferences'), isFalse);
      }
    });

    test('取得失敗でも例外を投げない', () {
      expect(remoteSource.contains('ServiceStatusUnavailable'), isTrue);
      expect(repository.contains('_cachedOrEmpty'), isTrue);
    });

    test('取得できないときに「正常」と断定しない', () {
      expect(statusScreen.contains('状況を取得できません'), isTrue);
      expect(model.contains("unknown('unknown', '確認中')"), isTrue);
    });
  });

  group('バナーがアプリを壊さない', () {
    test('取得失敗・読み込み中は何も出さない', () {
      expect(banner.contains('orElse: () => const SizedBox.shrink()'), isTrue);
    });

    test('全画面ブロックを作らない', () {
      for (final source in [banner, homeScreen]) {
        expect(source.contains('showDialog'), isFalse);
        expect(source.contains('barrierDismissible'), isFalse);
        expect(source.contains('ModalBarrier'), isFalse);
        expect(source.contains('AbsorbPointer'), isFalse);
        expect(source.contains('IgnorePointer'), isFalse);
        expect(source.contains('WillPopScope'), isFalse);
        expect(source.contains('PopScope'), isFalse);
      }
    });

    test('閉じられない設定でも操作を止めない（閉じるボタンを出さないだけ）', () {
      expect(banner.contains('if (incident.bannerDismissible)'), isTrue);
    });

    test('遷移先が固定 Route のみ', () {
      expect(banner.contains('RouteNames.serviceStatus'), isTrue);
      expect(banner.contains('http'), isFalse);
      expect(banner.contains('Uri.parse'), isFalse);
      // payload から route を受け取らない。
      expect(banner.contains("incident.route"), isFalse);
    });

    test('重大度を色だけでなく文字でも示す', () {
      expect(banner.contains('incident.severity.label'), isTrue);
      expect(banner.contains('incident.status.label'), isTrue);
    });

    test('Home が Bottom Navigation を壊していない', () {
      expect(homeScreen.contains('AdBannerSlot'), isTrue);
      expect(homeScreen.contains('ServiceStatusBanner'), isTrue);
    });

    test('Dismiss が Incident + Version 単位', () {
      expect(repository.contains('incident.version > record.incidentVersion'),
          isTrue);
      expect(model.contains('incidentVersion'), isTrue);
    });

    test('閉じられない告知は Dismiss を保存しない', () {
      expect(repository.contains('if (!incident.bannerDismissible) return;'),
          isTrue);
    });
  });

  group('サービス状況画面の導線', () {
    test('FAQ・問い合わせへの固定導線がある', () {
      expect(statusScreen.contains('RouteNames.faq'), isTrue);
      expect(statusScreen.contains('RouteNames.contact'), isTrue);
    });

    test('外部 URL・EC リンクを作らない', () {
      for (final source in [statusScreen, banner]) {
        expect(source.contains('amazon.'), isFalse);
        expect(source.contains('rakuten.'), isFalse);
        expect(source.contains('https://'), isFalse);
      }
    });

    test('設定画面に導線がある', () {
      final settings =
          readSourceSync('lib/features/settings/screens/settings_screen.dart');
      expect(settings.contains('RouteNames.serviceStatus'), isTrue);
      expect(settings.contains('サービス状況'), isTrue);
    });

    test('Route が未ログインでも開ける', () {
      final router = readSourceSync('lib/core/router/app_router.dart');
      final allowlist = RegExp(r'_alwaysAccessiblePaths = \{([\s\S]*?)\};')
          .firstMatch(router)!
          .group(1)!;
      expect(allowlist.contains('RouteNames.serviceStatus'), isTrue);
    });
  });

  // ------------------------------------------------------------
  // OPS-3.1 表示補正
  // ------------------------------------------------------------
  group('OPS-3.1 の通知状態表示を補正している', () {
    final ticketTypes =
        readSourceSync('ops/src/features/tickets/ticketTypes.ts');

    test('Outbox の sent を「通知済み」と表示しない', () {
      final labels = RegExp(r'OUTBOX_STATUS_LABELS[\s\S]*?\};')
          .firstMatch(ticketTypes)!
          .group(0)!;
      expect(labels.contains("sent: '通知済み'"), isFalse);
      expect(labels.contains('端末送信済み'), isFalse);
      expect(labels.contains('配信完了'), isFalse);
      expect(labels.contains("sent: 'Pushキュー投入済み'"), isTrue);
    });

    test('Push Job の状態を別物として定義している', () {
      expect(ticketTypes.contains('PUSH_JOB_STATUS_LABELS'), isTrue);
      expect(ticketTypes.contains("sent: 'FCM受付済み'"), isTrue);
    });

    test('端末到達を保証しない旨の文言がある', () {
      expect(ticketTypes.contains('PUSH_DELIVERY_DISCLAIMER'), isTrue);
      expect(ticketTypes.contains('端末に通知が表示されたことまでは確認できません'), isTrue);
    });

    test('通知処理・冪等・Retry を変更していない（0033 のまま）', () {
      final notifySql = readSourceSync(
          'supabase/migrations/0033_support_ticket_notifications.sql');
      expect(notifySql.contains('for update skip locked'), isTrue);
      expect(notifySql.contains('on conflict (dedupe_key) do nothing'), isTrue);
      // 0034 は参照用の集計 RPC を足すだけ。
      expect(sql.contains('claim_support_ticket_notification_outbox'), isFalse);
      expect(sql.contains('complete_support_ticket_notification'), isFalse);
      expect(sql.contains('get_ops_ticket_push_job_state'), isTrue);
    });
  });
}
