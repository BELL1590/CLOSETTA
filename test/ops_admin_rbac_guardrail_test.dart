import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-1 で追加した管理Web用 RBAC / AAL2 / 監査ログ migration の
/// セキュリティ条件をソース検査で担保する。
///
/// 目的は「既存の Flutter / Supabase / 管理者 / Push / 課金 / AI Provider の
/// セキュリティを弱めていないこと」を Flutter 側のテストでも検知できるように
/// すること。Ops 側（ops/tests/supabaseGuardrail.test.ts）と重複するが、
/// Flutter だけを回す環境でも退行を捕まえられるようにする。
///
/// 改行を含むパターンを比較するため、読み込み時に LF へ正規化する
/// （Windows の CRLF チェックアウトでも同じ条件で検査する）。
void main() {
  final ops =
      readSourceSync('supabase/migrations/0028_ops_admin_rbac_audit.sql');
  final legacyAdmin =
      readSourceSync('supabase/migrations/0016_admin_dashboard.sql');
  final broadcasts =
      readSourceSync('supabase/migrations/0026_notification_broadcasts.sql');

  /// 空白の揺れを無視して部分一致を見るための正規化。
  final flat = ops.replaceAll(RegExp(r'\s+'), ' ');

  group('既存の管理者基盤を壊していない', () {
    test('0016 の admin_users / is_admin() 定義がそのまま残っている', () {
      expect(
          legacyAdmin.contains('create table if not exists public.admin_users'),
          isTrue);
      expect(legacyAdmin.contains('create policy "admin_users_select_self"'),
          isTrue);
      expect(
          legacyAdmin.contains('create or replace function public.is_admin()'),
          isTrue);
    });

    test('0028 は admin_users を drop / rename しない', () {
      expect(RegExp(r'drop\s+table[^;]*admin_users').hasMatch(ops), isFalse);
      expect(RegExp(r'alter\s+table[^;]*admin_users[^;]*rename').hasMatch(ops),
          isFalse);
    });

    test('0028 は admin_users へ書き込みポリシーを作らない', () {
      expect(
          RegExp(r'create\s+policy\s+"[^"]+"\s+on\s+public\.admin_users')
              .hasMatch(ops),
          isFalse);
    });

    test('既存 role 値と新 role 値の両方を許可する', () {
      final match =
          RegExp(r'admin_users_role_check\s+check \(role in \(([^)]*)\)\)')
              .firstMatch(flat);
      expect(match, isNotNull);
      final allowed = match!.group(1)!;
      for (final role in [
        'owner',
        'operations_admin',
        'support',
        'billing',
        'readonly',
      ]) {
        expect(allowed.contains("'$role'"), isTrue, reason: role);
      }
    });

    test('is_admin() の grant を狭めない（authenticated / service_role 維持）', () {
      expect(
          ops.contains(
              'grant execute on function public.is_admin() to authenticated'),
          isTrue);
      expect(
          ops.contains(
              'grant execute on function public.is_admin() to service_role'),
          isTrue);
      expect(ops.contains('revoke all on function public.is_admin() from anon'),
          isTrue);
    });

    test('is_admin() は auth.uid() と is_active で判定する', () {
      final body = RegExp(r'create or replace function public\.is_admin\(\)'
              r'[\s\S]*?\$\$;')
          .firstMatch(ops)
          ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains('auth.uid()'), isTrue);
      expect(body.contains('is_active'), isTrue);
      expect(body.contains('security definer'), isTrue);
      expect(body.contains('set search_path = public'), isTrue);
    });
  });

  group('既存の Push / 課金 / AI 基盤に触っていない', () {
    test('0026 の一斉Push RLS・冪等キー・revoke がそのまま残っている', () {
      expect(
          broadcasts.contains(
              'using (auth.uid() = created_by and public.is_admin())'),
          isTrue);
      expect(
          broadcasts.contains('idempotency_key text not null unique'), isTrue);
      expect(broadcasts.contains('revoke all on function'), isTrue);
    });

    test('0028 は通知・課金・クレジットのテーブルを変更しない', () {
      for (final table in [
        'notification_jobs',
        'notification_settings',
        'device_push_tokens',
        'notification_broadcasts',
        'subscriptions',
        'revenuecat_webhook_events',
        'user_credit_balances',
        'credit_transactions',
      ]) {
        expect(
            RegExp('(alter|drop)\\s+table[^;]*$table').hasMatch(ops), isFalse,
            reason: '0028 が $table を変更している');
      }
    });

    test('0028 は既存テーブルへポリシーを追加・削除しない', () {
      final policyTargets = RegExp(r'(create|drop) policy[^;]*on public\.(\w+)')
          .allMatches(ops)
          .map((m) => m.group(2))
          .toSet();
      expect(policyTargets, equals({'admin_audit_logs'}));
    });
  });

  group('AAL2 をサーバー側で強制している', () {
    test('has_admin_permission は aal2・is_active・auth.uid() を要求する', () {
      final body =
          RegExp(r'create or replace function public\.has_admin_permission\('
                  r'[\s\S]*?\$\$;')
              .firstMatch(ops)
              ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains("auth.jwt() ->> 'aal'"), isTrue);
      expect(body.contains("= 'aal2'"), isTrue);
      expect(body.contains('is_active'), isTrue);
      expect(body.contains('auth.uid()'), isTrue);
      // クライアントから user_id を受け取らない。
      expect(body.contains('p_user_id'), isFalse);
    });

    test('AAL1 では permissions を空で返し、非adminは 42501', () {
      final body = RegExp(
              r'create or replace function public\.get_current_admin_context\(\)'
              r'[\s\S]*?\$\$;')
          .firstMatch(ops)
          ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains("v_aal = 'aal2'"), isTrue);
      expect(body.contains("'[]'::jsonb"), isTrue);
      expect(body.contains("errcode = '42501'"), isTrue);
    });

    test('ダッシュボード集計も dashboard.read を要求する', () {
      final body = RegExp(
              r'create or replace function public\.get_ops_dashboard_summary\(\)'
              r'[\s\S]*?\$\$;')
          .firstMatch(ops)
          ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains("has_admin_permission('dashboard.read')"), isTrue);
      expect(body.contains("errcode = '42501'"), isTrue);
    });
  });

  group('監査ログを一般ユーザーが変更できない', () {
    test('SELECT ポリシーだけを作り、audit.read を要求する', () {
      final policies = RegExp(
              r'create policy "[^"]+" on public\.admin_audit_logs\s+for (\w+)')
          .allMatches(ops)
          .map((m) => m.group(1))
          .toList();
      expect(policies, equals(['select']));
      expect(
          flat.contains('using (public.has_admin_permission(\'audit.read\'))'),
          isTrue);
    });

    test('authenticated へ insert/update/delete を grant しない', () {
      expect(
          ops.contains('revoke all on table public.admin_audit_logs '
              'from public, anon, authenticated'),
          isTrue);
      expect(
          ops.contains(
              'grant select on table public.admin_audit_logs to authenticated'),
          isTrue);
      expect(
          RegExp(r'grant[^;]*(insert|update|delete)[^;]*admin_audit_logs'
                  r'[^;]*to authenticated')
              .hasMatch(ops),
          isFalse);
    });

    test('delete を誰にも grant しない', () {
      expect(RegExp(r'grant[^;]*delete[^;]*admin_audit_logs').hasMatch(ops),
          isFalse);
    });

    test('RLS を有効化している', () {
      expect(
          ops.contains(
              'alter table public.admin_audit_logs enable row level security'),
          isTrue);
    });
  });

  group('監査ログに秘密情報を入れない', () {
    test('actor / aal をクライアントから受け取らない', () {
      final body =
          RegExp(r'create or replace function public\.log_admin_audit\('
                  r'[\s\S]*?\$\$;')
              .firstMatch(ops)
              ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains('auth.uid()'), isTrue);
      expect(RegExp(r'p_actor_user_id|p_actor_role|p_aal\b').hasMatch(body),
          isFalse);
    });

    test('ip_hash を引数に取らない（詐称できるため）', () {
      final signature =
          RegExp(r'create or replace function public\.log_admin_audit\('
                  r'([\s\S]*?)\) returns uuid')
              .firstMatch(ops)
              ?.group(1);
      expect(signature, isNotNull);
      expect(signature!.contains('p_ip_hash'), isFalse);
    });

    test('メール・Token・credential の混入を SQL 側で拒否する', () {
      expect(
          ops.contains(
              'create or replace function public.assert_no_sensitive_text'),
          isTrue);
      expect(ops.contains('must not contain an email address'), isTrue);
      expect(ops.contains('must not contain a token'), isTrue);
      expect(ops.contains('must not contain a credential'), isTrue);
      for (final field in [
        "'reason'",
        "'target_id'",
        "'user_agent_summary'",
        "'before_summary'",
        "'after_summary'",
      ]) {
        expect(ops.contains('assert_no_sensitive_text($field'), isTrue,
            reason: field);
      }
    });

    test('失敗・拒否も記録できる', () {
      expect(
          flat.contains("check (result in ('success', 'failure', 'denied'))"),
          isTrue);
    });
  });

  group('Permission カタログを直接読ませない', () {
    test('RLS 有効かつポリシーなし', () {
      expect(
          ops.contains(
              'alter table public.admin_permissions enable row level security'),
          isTrue);
      expect(
          ops.contains('alter table public.admin_role_permissions '
              'enable row level security'),
          isTrue);
      expect(
          RegExp(r'create policy[^;]*on public\.admin_permissions')
              .hasMatch(ops),
          isFalse);
      expect(
          RegExp(r'create policy[^;]*on public\.admin_role_permissions')
              .hasMatch(ops),
          isFalse);
    });

    test('authenticated から全権限を revoke する', () {
      expect(
          ops.contains('revoke all on table public.admin_permissions '
              'from public, anon, authenticated'),
          isTrue);
      expect(
          ops.contains('revoke all on table public.admin_role_permissions '
              'from public, anon, authenticated'),
          isTrue);
    });

    test('高権限を owner 以外へ配らない', () {
      final mapping = RegExp(
              r'insert into public\.admin_role_permissions \(role, permission_key\)'
              r' values([\s\S]*?)on conflict')
          .firstMatch(ops)
          ?.group(1);
      expect(mapping, isNotNull);
      for (final permission in [
        'admin.manage',
        'user.sensitive.read',
        'ai.route.write',
      ]) {
        final rows = RegExp("\\('(\\w+)', '${RegExp.escape(permission)}'\\)")
            .allMatches(mapping!)
            .map((m) => m.group(0))
            .toList();
        expect(rows, equals(["('owner', '$permission')"]), reason: permission);
      }
    });

    test('readonly に書き込み権限を与えない', () {
      final mapping = RegExp(
              r'insert into public\.admin_role_permissions \(role, permission_key\)'
              r' values([\s\S]*?)on conflict')
          .firstMatch(ops)
          ?.group(1);
      for (final permission in [
        'faq.write',
        'ticket.reply',
        'notification.send',
        'incident.write',
        'refund.approve',
        'release.write',
      ]) {
        expect(mapping!.contains("('readonly', '$permission')"), isFalse,
            reason: permission);
      }
    });
  });

  group('security definer の作法', () {
    test('security definer 関数はすべて search_path を固定する', () {
      final definers =
          RegExp(r'create or replace function public\.\w+\([\s\S]*?\$\$;')
              .allMatches(ops)
              .map((m) => m.group(0)!)
              .where((fn) => fn.contains('security definer'))
              .toList();
      expect(definers.length, greaterThanOrEqualTo(5));
      for (final fn in definers) {
        expect(fn.contains('set search_path = public'), isTrue,
            reason: fn.substring(0, 70));
      }
    });

    test('anon へ管理系 RPC を grant しない', () {
      expect(
          RegExp(r'grant execute on function public\.\w+[^;]*to anon')
              .hasMatch(ops),
          isFalse);
    });

    test('管理系 RPC は public / anon から revoke する', () {
      for (final fn in [
        'public.current_admin_aal()',
        'public.has_admin_permission(text)',
        'public.get_current_admin_context()',
        'public.get_ops_dashboard_summary()',
      ]) {
        expect(ops.contains('revoke all on function $fn from public, anon'),
            isTrue,
            reason: fn);
      }
    });
  });

  group('既存 Flutter 管理画面を削除していない', () {
    test('管理ダッシュボード / テストPush / AI Provider 画面が残っている', () {
      for (final path in [
        'lib/features/admin/screens/admin_dashboard_screen.dart',
        'lib/features/admin/screens/admin_test_notification_screen.dart',
        'lib/features/settings/screens/ai_provider_admin_screen.dart',
      ]) {
        expect(readSourceSync(path).isNotEmpty, isTrue, reason: path);
      }
    });

    test('管理者ルートが router に残っている', () {
      final routes = readSourceSync('lib/core/router/route_names.dart');
      expect(routes.contains("adminDashboard = '/settings/admin'"), isTrue);
      expect(routes.contains("aiProviderAdmin = '/settings/admin/ai-provider'"),
          isTrue);
      expect(routes.contains("adminTestPush = '/settings/admin/test-push'"),
          isTrue);
    });
  });

  group('Ops Web が service_role を持たない', () {
    test('ops/ のソースに service_role・秘密キーが現れない', () {
      for (final entry in sourcesIn('ops/src', const {'.ts', '.tsx'})) {
        expect(entry.source.contains('SERVICE_ROLE'), isFalse,
            reason: entry.path);
        expect(
            RegExp(r'eyJ[A-Za-z0-9_-]{20,}\.').hasMatch(entry.source), isFalse,
            reason: entry.path);
      }
    });

    test('ops/.env.example が禁止 Secret を定義しない', () {
      final envExample = readSourceSync('ops/.env.example');
      for (final name in [
        'SUPABASE_SERVICE_ROLE_KEY',
        'GEMINI_API_KEY',
        'OPENAI_API_KEY',
        'REVENUECAT_WEBHOOK_SECRET',
        'FCM_SERVICE_ACCOUNT',
        'APNS_PRIVATE_KEY',
      ]) {
        expect(envExample.contains('VITE_$name='), isFalse, reason: name);
        expect(RegExp('^\\s*$name\\s*=', multiLine: true).hasMatch(envExample),
            isFalse,
            reason: name);
      }
    });
  });
}
